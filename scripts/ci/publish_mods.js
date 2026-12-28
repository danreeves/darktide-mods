#!/usr/bin/env node
/**
 * Detect changed mods and upload them to Nexus Mods using the v3 API.
 *
 * Reads version and the Nexus Mods homepage from each mod's info.json. The Nexus mod ID is
 * extracted from the homepage URL, and the file_group_id is resolved automatically from the API.
 * The script selects the most recently updated active file group, falling back to all groups when
 * none are active.
 *
 * Usage:
 *     node scripts/ci/publish_mods.js [--dry-run]
 *
 * Required environment variables (unless --dry-run):
 *     NEXUSMODS_APIKEY       Your Nexus Mods v3 API key
 *     GITHUB_SHA              The current commit SHA
 *     GITHUB_BEFORE           The previous commit SHA (set by GitHub Actions on push)
 *
 * Optional environment variables:
 *     NEXUSMODS_GAME_DOMAIN   Nexus Mods game domain slug (default: warhammer40kdarktide)
 */

"use strict";

const { spawnSync } = require("child_process");
const fs = require("fs");
const fsp = require("fs/promises");
const path = require("path");
const https = require("https");
const http = require("http");

const NULL_COMMIT = "0000000000000000000000000000000000000000";
const API_BASE = (
  process.env.NEXUSMODS_API_BASE || "https://api.nexusmods.com/v3"
).replace(/\/$/, "");
const GAME_DOMAIN = process.env.NEXUSMODS_GAME_DOMAIN || "warhammer40kdarktide";
const DEFAULT_CONCURRENCY = 6;
const DEBUG = process.env.PUBLISH_DEBUG === "1" || process.env.DEBUG === "1";

function execCmd(args) {
  const result = spawnSync(args[0], args.slice(1), { encoding: "utf8" });
  return (result.stdout || "").trim();
}

async function apiRequest(method, urlPath, apiKey, body) {
  const url = `${API_BASE}${urlPath}`;
  const headers = {
    apikey: apiKey,
    "User-Agent": "danreeves/darktide-mods publish script",
  };
  const init = { method };
  if (body !== undefined) {
    headers["Content-Type"] = "application/json";
    init.body = JSON.stringify(body);
  }
  init.headers = headers;

  const resp = await fetch(url, init);
  const text = await resp.text();
  if (DEBUG) {
    try {
      console.log(`  HTTP ${resp.status} ${method} ${url}`);
      console.log("  Response headers:", Object.fromEntries(resp.headers.entries()));
      console.log("  Response body:", text);
    } catch (e) {
      // ignore debug logging errors
    }
  }
  if (!resp.ok) {
    throw new Error(`HTTP ${resp.status} from ${method} ${url}: ${text}`);
  }
  const parsed = JSON.parse(text);
  console.log(
    `  Response from ${method} ${url}:`,
    JSON.stringify(parsed, null, 2),
  );
  return parsed.data ?? parsed;
}

function extractModInfo(filePath) {
  let metadata;
  try {
    metadata = JSON.parse(fs.readFileSync(filePath, "utf8"));
    if (
      metadata === null ||
      typeof metadata !== "object" ||
      Array.isArray(metadata)
    ) {
      throw new Error("metadata must be a JSON object");
    }
  } catch (e) {
    console.error("Warning: could not parse " + filePath + ": " + e.message);
    return null;
  }

  const homepageM =
    typeof metadata.homepage === "string"
      ? metadata.homepage.match(/\/mods\/(\d+)(?:[/?#]|$)/)
      : null;

  return {
    version: typeof metadata.version === "string" ? metadata.version : null,
    mod_id: homepageM ? homepageM[1] : null,
  };
}

async function resolveFileGroupId(modId, apiKey) {
  const modInfo = await apiRequest(
    "GET",
    `/games/${GAME_DOMAIN}/mods/${modId}`,
    apiKey,
  );
  const modUuid = modInfo.id;
  if (!modUuid) {
    throw new Error(
      `Unexpected response from API: no 'id' field for mod ${modId}`,
    );
  }
  const filesInfo = await apiRequest("GET", `/mods/${modUuid}/files`, apiKey);
  const files = filesInfo.mod_files || [];

  if (files.length === 0) {
    throw new Error(
      `No mod files found for mod ${modId}. Create a mod file (update group) on Nexus Mods first.`,
    );
  }

  const activeFiles = files.filter((f) => f.is_active);
  const candidates = activeFiles.length > 0 ? activeFiles : files;

  candidates.sort((a, b) => {
    const aTime = a.last_file_uploaded_at
      ? new Date(a.last_file_uploaded_at).getTime()
      : 0;
    const bTime = b.last_file_uploaded_at
      ? new Date(b.last_file_uploaded_at).getTime()
      : 0;
    return bTime - aTime;
  });

  if (candidates.length > 1) {
    console.log(
      `  Multiple mod files for mod ${modId}, using most recently updated: ${candidates[0].id} (${candidates[0].name || "?"})`,
    );
  }

  const fileId = candidates[0].id;
  if (!fileId) {
    throw new Error(
      `Unexpected response from API: no 'id' in mod file for mod ${modId}`,
    );
  }
  return { fileId, nexusModId: modUuid };
}

function getChangelogText(modName, version) {
  const changelogPath = `${modName}/CHANGELOG.md`;
  if (!fs.existsSync(changelogPath)) return null;

  const lines = fs
    .readFileSync(changelogPath, "utf8")
    .split(/\r?\n/);
  const headingIndex = lines.findIndex((line) => {
    const match = line.match(/^#{1,6}\s+(.+?)\s*#*$/);
    return match && match[1] === version;
  });
  if (headingIndex === -1) return null;

  const section = [];
  for (let i = headingIndex + 1; i < lines.length; i += 1) {
    if (/^#{1,6}\s+/.test(lines[i])) break;
    section.push(lines[i]);
  }

  const changelogText = section.join("\n").trim();
  return changelogText || null;
}

async function publishChangelog(nexusModId, version, changelogText, apiKey) {
  await apiRequest("POST", `/mods/${nexusModId}/changelogs`, apiKey, {
    version,
    changelog: changelogText,
  });
  console.log(`  Changelog published for ${version}`);
}

function getPrevVersion(filePath, before) {
  if (!before || before === NULL_COMMIT) return null;
  const result = spawnSync("git", ["show", `${before}:${filePath}`], {
    encoding: "utf8",
  });
  const content = result.stdout || "";
  if (!content) return null;
  try {
    const metadata = JSON.parse(content);
    return typeof metadata.version === "string" ? metadata.version : null;
  } catch (e) {
    return null;
  }
}

function getChangedModFiles(before, sha) {
  let output;
  if (!before || before === NULL_COMMIT) {
    output = execCmd(["git", "ls-files", "*/info.json"]);
  } else {
    output = execCmd([
      "git",
      "diff",
      "--name-only",
      before,
      sha,
      "--",
      "*/info.json",
    ]);
  }
  return output
    .split("\n")
    .map((l) => l.trim())
    .filter((l) => l && !l.startsWith(".template-dmf/"));
}

function zipMod(modName) {
  const result = spawnSync("zip", ["-r", `${modName}.zip`, modName], {
    encoding: "utf8",
  });
  return result.status === 0 && fs.existsSync(`${modName}.zip`);
}

async function uploadPart(fileHandle, partUrl, partNumber, totalParts, partSize) {
  const buffer = Buffer.alloc(partSize);
  const offset = (partNumber - 1) * partSize;
  const { bytesRead } = await fileHandle.read(buffer, 0, partSize, offset);
  const partData = bytesRead < partSize ? buffer.subarray(0, bytesRead) : buffer;

  console.log(
    `  Uploading part ${partNumber}/${totalParts} (${bytesRead} bytes)...`,
  );
  const resp = await fetch(partUrl, {
    method: "PUT",
    headers: {
      "Content-Type": "application/octet-stream",
      "Content-Length": String(bytesRead),
    },
    body: partData,
  });

  if (!resp.ok) {
    const text = await resp.text();
    throw new Error(
      `HTTP ${resp.status} uploading part ${partNumber}: ${text}`,
    );
  }

  const etag = resp.headers.get("ETag");
  if (!etag) {
    throw new Error(`No ETag returned for part ${partNumber}`);
  }
  return { partNumber, etag: etag.replace(/"/g, "") };
}

async function uploadParts(
  zipPath,
  partUrls,
  partSize,
  concurrency = DEFAULT_CONCURRENCY,
) {
  const fileHandle = await fsp.open(zipPath, "r");
  const results = [];
  const totalParts = partUrls.length;

  try {
    // Process parts in batches for controlled concurrency.
    for (let i = 0; i < totalParts; i += concurrency) {
      const batch = partUrls.slice(i, i + concurrency);
      const batchResults = await Promise.all(
        batch.map((url, batchIndex) =>
          uploadPart(fileHandle, url, i + batchIndex + 1, totalParts, partSize),
        ),
      );
      results.push(...batchResults);
    }
  } finally {
    await fileHandle.close();
  }

  return results;
}

function buildCompleteMultipartXml(parts) {
  const partElements = parts
    .map(
      ({ partNumber, etag }) =>
        `  <Part>\n    <PartNumber>${partNumber}</PartNumber>\n    <ETag>${etag}</ETag>\n  </Part>`,
    )
    .join("\n");
  return `<CompleteMultipartUpload>\n${partElements}\n</CompleteMultipartUpload>`;
}

async function completeMultipartUpload(completeUrl, parts) {
  const xml = buildCompleteMultipartXml(parts);
  if (DEBUG) {
    console.log(`  Completing multipart upload with XML:\n${xml}`);
  }
  const resp = await fetch(completeUrl, {
    method: "POST",
    headers: { "Content-Type": "application/xml" },
    body: xml,
  });
  if (!resp.ok) {
    const text = await resp.text();
    throw new Error(
      `HTTP ${resp.status} completing multipart upload: ${text}`,
    );
  }
}

async function pollUntilAvailable(uploadId, apiKey) {
  for (let attempt = 0; attempt < 60; attempt++) {
    const stateInfo = await apiRequest("GET", `/uploads/${uploadId}`, apiKey);
    const state = stateInfo.state;
    console.log(`    State: ${state}`);
    if (state === "available") return;
    const delay = Math.min(2 * Math.pow(1.5, attempt), 30) * 1000;
    await new Promise((resolve) => setTimeout(resolve, delay));
  }
  throw new Error(
    `Timed out waiting for upload ${uploadId} to become available`,
  );
}

async function uploadMod(modName, zipPath, version, fileGroupId, apiKey) {
  const fileSize = fs.statSync(zipPath).size;
  const zipBasename = path.basename(zipPath);

  console.log(
    `  Creating multipart upload (${zipBasename}, ${fileSize} bytes)...`,
  );
  const uploadInfo = await apiRequest("POST", "/uploads/multipart", apiKey, {
    filename: zipBasename,
    size_bytes: String(fileSize),
  });
  const uploadId = uploadInfo.id;
  const partUrls = uploadInfo.part_presigned_urls;
  const partSize = uploadInfo.part_size_bytes;
  const completeUrl = uploadInfo.complete_presigned_url;
  if (DEBUG) {
    try {
      console.log(`  Multipart parts: ${partUrls.length}`);
      const u = new URL(partUrls[0]);
      console.log(
        "  First part params:",
        Object.fromEntries(u.searchParams.entries()),
      );
      const cu = new URL(completeUrl);
      console.log(
        "  Complete URL params:",
        Object.fromEntries(cu.searchParams.entries()),
      );
    } catch (e) {}
  }
  console.log(
    `  Upload ID: ${uploadId} (${partUrls.length} part(s) of ${partSize} bytes each)`,
  );

  const parts = await uploadParts(zipPath, partUrls, partSize);
  console.log(`  Uploaded ${parts.length} part(s).`);

  console.log("  Completing multipart upload...");
  await completeMultipartUpload(completeUrl, parts);

  console.log("  Finalising upload...");
  await apiRequest("POST", `/uploads/${uploadId}/finalise`, apiKey);

  console.log("  Waiting for upload to be processed...");
  await pollUntilAvailable(uploadId, apiKey);

  console.log(`  Creating new version in file group ${fileGroupId}...`);
  const result = await apiRequest(
    "POST",
    `/mod-files/${fileGroupId}/versions`,
    apiKey,
    {
      upload_id: uploadId,
      name: modName,
      version,
      file_category: "main",
      // Archive the existing file when uploading a new version
      archive_existing_file: true,
      // Show the new version on the mod page too, which Nexus doesn't do by default
      update_mod_version: true,
    },
  );
  const versionId = result.version.id;
  console.log(`  Done — new version ID: ${versionId}`);
  return versionId;
}

async function main() {
  const dryRun = process.argv.includes("--dry-run");

  let sha, before, apiKey;

  if (dryRun) {
    sha = execCmd(["git", "rev-parse", "HEAD"]);
    const r = spawnSync("git", ["rev-parse", "main"], { encoding: "utf8" });
    before = r.status === 0 ? r.stdout.trim() : null;
    apiKey = null;
    console.log(`Dry run mode — SHA=${sha}, before=${before}`);
  } else {
    apiKey = process.env.NEXUSMODS_APIKEY;
    sha = process.env.GITHUB_SHA;
    before = process.env.GITHUB_BEFORE || null;

    if (!apiKey) {
      console.error("Error: NEXUSMODS_APIKEY is not set");
      process.exit(1);
    }
    if (!sha) {
      console.error("Error: GITHUB_SHA is not set");
      process.exit(1);
    }
  }

  const modFiles = getChangedModFiles(before, sha);

  if (modFiles.length === 0) {
    console.log("No changed info.json files detected.");
    process.exit(0);
  }

  const uploaded = [];
  const skipped = [];

  for (const filePath of modFiles) {
    const cur = extractModInfo(filePath);
    if (!cur || !cur.version) {
      console.log("Skipping " + filePath + ": version is not set in info.json");
      continue;
    }

    const prevVersion = getPrevVersion(filePath, before);
    if (cur.version === prevVersion) continue;

    const modName = path.posix.dirname(filePath).split("/")[0];

    if (!cur.mod_id) {
      console.log(`Skipping ${modName}: Nexus Mods homepage is not set in info.json`);
      skipped.push(modName);
      continue;
    }

    if (dryRun) {
      const changelogText = getChangelogText(modName, cur.version);
      console.log(
        `  Dry run: would resolve file_group_id from API for mod_id=${cur.mod_id}`,
      );
      if (changelogText) {
        console.log(`  Dry run: would publish changelog for ${cur.version}:`);
        console.log(changelogText);
      } else {
        console.warn(
          `  Dry run: no changelog found for ${modName} v${cur.version}`,
        );
      }
      uploaded.push(modName);
      continue;
    }

    let fileGroupId;
    let nexusModId;
    let changelogText;
    try {
      console.log(
        `  Resolving file_group_id from API for mod_id=${cur.mod_id}...`,
      );
      ({ fileId: fileGroupId, nexusModId } = await resolveFileGroupId(
        cur.mod_id,
        apiKey,
      ));
      console.log(`  Resolved file_group_id: ${fileGroupId}`);
      changelogText = getChangelogText(modName, cur.version);
    } catch (e) {
      console.error(`Skipping ${modName}: ${e.message}`);
      skipped.push(modName);
      continue;
    }

    console.log(
      `\nProcessing ${modName} v${cur.version} (file_group_id=${fileGroupId})...`,
    );

    if (dryRun) {
      console.log(`  Dry run: would zip and upload ${modName}`);
      uploaded.push(modName);
      continue;
    }

    if (!zipMod(modName)) {
      console.error(`Error: failed to create ${modName}.zip`);
      continue;
    }

    try {
      await uploadMod(
        modName,
        `${modName}.zip`,
        cur.version,
        fileGroupId,
        apiKey,
      );
      uploaded.push(modName);
      if (changelogText) {
        try {
          await publishChangelog(nexusModId, cur.version, changelogText, apiKey);
        } catch (e) {
          console.error(
            `Warning: failed to publish ${modName} changelog: ${e.message}`,
          );
        }
      }
    } catch (e) {
      console.error(`Error uploading ${modName}: ${e.message}`);
    }
  }

  console.log();
  if (uploaded.length > 0) {
    const verb = dryRun ? "Would upload" : "Uploaded";
    console.log(`${verb} ${uploaded.length} mod(s): ${uploaded.join(", ")}`);
  } else {
    console.log("No mods were uploaded.");
  }

  if (skipped.length > 0) {
    console.log(
      `Skipped ${skipped.length} mod(s) with no file_group_id: ${skipped.join(", ")}`,
    );
  }

  process.exit(0);
}

main().catch((e) => {
  console.error(e.message);
  process.exit(1);
});
