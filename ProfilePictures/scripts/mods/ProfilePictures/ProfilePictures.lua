local mod = get_mod("ProfilePictures")

--- Every picture the mod holds a url loader reference for, keyed by profile url plus size and background, or `#raw`.
-- The loader refcounts by image url, so each entry keeps the url that loaded to give its reference back with.
local cache = mod:persistent_table("texture_cache")

--- Profile requests in flight, keyed like the texture cache. Not persistent, as a reload leaves the promises behind.
local pending_requests = {}

local math_clamp = math.clamp
local math_floor = math.floor
local string_byte = string.byte
local string_find = string.find
local string_format = string.format
local string_gsub = string.gsub
local string_match = string.match
local string_sub = string.sub

local DEFAULT_PROXY_PATH = "/avatar?url="

local DEFAULT_STEAM_WORKER_URL = "https://steam-profile-xml-to-json.dnrvs.workers.dev"
local DEFAULT_XBOX_WORKER_URL = "https://xboxapi-workers.dnrvs.workers.dev"
--- Test deployment of PsnAPI-Workers until its host is decided. The psn_worker_url placeholder shows it too.
local DEFAULT_PSN_WORKER_URL = "https://psnapi-workers.lucleto.workers.dev"

--- The resize workers reject anything outside this range.
local PROFILE_PICTURE_SIZE_MIN = 50
local PROFILE_PICTURE_SIZE_MAX = 90

--- HUD pictures are drawn as they are, so they skip /resize and are cached apart from the resized ones.
local RAW_CACHE_SUFFIX = "#raw"

--- Close to the size the HUD draws gamerpics at. Xbox serves them at up to 1080x1080 and scales them on request.
local XBOX_HUD_GAMERPIC_QUERY = "w=208&h=208"

--- Kept out of the settings lookup path. Changed in place, as PlayerPanel holds a reference to it.
local player_panel_settings = {
	portrait_frames = true,
	picture_scale = 1,
	background_color = { 255, 0, 0, 0 },
}

mod.player_panel_settings = player_panel_settings

--- Part of the texture cache key, which every portrait load builds, so keep it out of the settings lookup path.
local profile_picture_size, profile_picture_size_cache_suffix

--- Caches `Profile picture size` within the workers' limits, with its cache key suffix and the HUD's scale.
local function _cache_profile_picture_size()
	local size = mod:get("profile_picture_size")

	if type(size) ~= "number" then
		size = PROFILE_PICTURE_SIZE_MAX
	end

	size = math_floor(math_clamp(size, PROFILE_PICTURE_SIZE_MIN, PROFILE_PICTURE_SIZE_MAX) + 0.5)

	-- A slider drag fires this every frame, so only build the suffix when the value actually moved
	if size ~= profile_picture_size then
		profile_picture_size = size
		profile_picture_size_cache_suffix = "#profile_picture_size=" .. size
		player_panel_settings.picture_scale = size / PROFILE_PICTURE_SIZE_MAX
	end
end

--- Part of the /resize url and the texture cache key, so kept out of the settings lookup path as well.
local profile_picture_background_rgb, profile_picture_background, profile_picture_background_cache_suffix

--- Returns a colour channel as a whole number from 0 to 255, or 0 for anything but a number.
-- param: value channel from the settings
-- treturn: int
local function _color_channel(value)
	if type(value) ~= "number" then
		return 0
	end

	return math_floor(math_clamp(value, 0, 255) + 0.5)
end

--- Caches `Profile picture background` for the /resize url, the texture cache key and the HUD.
local function _cache_profile_picture_background()
	local color = mod:get("profile_picture_background")
	local red, green, blue = 0, 0, 0

	-- The widget stores ARGB, anything else falls back to black
	if type(color) == "table" then
		red = _color_channel(color[2])
		green = _color_channel(color[3])
		blue = _color_channel(color[4])
	end

	local rgb = red * 65536 + green * 256 + blue

	-- A colour drag fires this every frame, so only build the strings when the colour actually moved
	if rgb ~= profile_picture_background_rgb then
		local background_color = player_panel_settings.background_color

		profile_picture_background_rgb = rgb
		profile_picture_background = string_format("%02x%02x%02x", red, green, blue)
		profile_picture_background_cache_suffix = "#profile_picture_background=" .. profile_picture_background
		background_color[2] = red
		background_color[3] = green
		background_color[4] = blue
	end
end

--- Caches whether the HUD shows portrait frames.
local function _cache_portrait_frames()
	-- A setting that was never written stays enabled, so an update keeps the frames
	player_panel_settings.portrait_frames = mod:get("portrait_frames") ~= false
end

--- Returns a Steam avatar's url on the plain Valve host, with the original as a fallback.
-- `load_texture` fails on the Akamai and Cloudflare aliases for some players.
-- string: avatar_url url the profile returned
-- treturn: string url to try first
-- treturn: ?string the original url, nil if it is the first one already
local function _steam_avatar_urls(avatar_url)
	local preferred_url = string_gsub(avatar_url, "%.cloudflare%.steamstatic%.com", ".steamstatic.com")

	preferred_url = string_gsub(preferred_url, "%.akamai%.steamstatic%.com", ".steamstatic.com")

	if preferred_url ~= avatar_url then
		return preferred_url, avatar_url
	end

	return avatar_url
end

--- Percent-encodes a single byte.
-- string: char byte to encode
-- treturn: string
local function _encode_char(char)
	return string_format("%%%02X", string_byte(char))
end

--- Percent-encodes a url, so it can be passed as a query value.
-- string: image_url url to encode
-- treturn: string
local function _encoded_url(image_url)
	local encoded_url = string_gsub(image_url, "([^%w%-%_%.%~])", _encode_char)

	return encoded_url
end

--- Returns the url that loads a picture through the image proxy.
-- string: proxy_url prefix the picture url is appended to
-- string: image_url picture url
-- treturn: string
local function _proxied_url(proxy_url, image_url)
	return proxy_url .. _encoded_url(image_url)
end

--- Returns the worker url of a 90x100 png with the square picture centred on a background, so it isn't stretched.
-- The frame material draws transparent pixels in the colour they store, so the background is always sent.
-- string: resize_url prefix the picture url is appended to
-- string: image_url picture url
-- int: size side of the picture in pixels
-- string: background colour as six hex digits
-- treturn: string
local function _resize_url(resize_url, image_url, size, background)
	return resize_url .. _encoded_url(image_url) .. "&size=" .. size .. "&background=" .. background
end

--- Returns a gamerpic url that asks for the size the HUD uses.
-- string: image_url gamerpic url
-- treturn: string
local function _xbox_sized_image_url(image_url)
	local separator = string_find(image_url, "?", 1, true) and "&" or "?"

	return image_url .. separator .. XBOX_HUD_GAMERPIC_QUERY
end

--- Turns a typed proxy address into a prefix the picture url can be appended to.
-- Both `127.0.0.1:8123` and `http://127.0.0.1:8123/avatar?url=` work.
-- string: proxy_url typed address
-- treturn: ?string prefix, nil for a blank address or nothing but a scheme
local function _proxy_url_prefix(proxy_url)
	local prefix = string_match(proxy_url, "^%s*(.-)%s*$")

	if prefix == "" then
		return nil
	end

	local _, scheme_end = string_find(prefix, "://", 1, true)

	if not scheme_end then
		prefix = "http://" .. prefix
		scheme_end = 7
	end

	local last_char = string_sub(prefix, -1)

	-- Already ends where the picture url goes
	if last_char == "=" or last_char == "?" or last_char == "&" then
		return prefix
	end

	if string_find(prefix, "?", scheme_end + 1, true) then
		return prefix .. "&url="
	end

	if last_char == "/" then
		prefix = string_sub(prefix, 1, -2)
	end

	-- Nothing but a scheme
	if #prefix <= scheme_end then
		return nil
	end

	-- Only a host was given, so assume the endpoint of the shim from issue #208
	if not string_find(prefix, "/", scheme_end + 1, true) then
		return prefix .. DEFAULT_PROXY_PATH
	end

	return prefix .. "?url="
end

local _proxy_url_setting, _proxy_url_prefix_cache

--- Returns the prefix for the `Image proxy URL` setting.
-- treturn: ?string prefix, nil without a proxy
local function _image_proxy_prefix()
	local setting = mod:get("image_proxy_url")

	if type(setting) ~= "string" or setting == "" then
		return nil
	end

	-- Only re-parse when the setting actually changed
	if setting ~= _proxy_url_setting then
		_proxy_url_setting = setting
		_proxy_url_prefix_cache = _proxy_url_prefix(setting)
	end

	return _proxy_url_prefix_cache
end

--- Returns the urls to try in turn: the preferred one if there is one, then the picture itself.
-- With an image proxy, both go through it first.
-- ?string: preferred_image_url resized or scaled picture
-- string: image_url picture url
-- ?string: fallback_image_url another url of the same picture
-- treturn: tab array of urls
local function _image_urls(preferred_image_url, image_url, fallback_image_url)
	local proxy_url = _image_proxy_prefix()

	-- Try the proxy first, also for the preferred picture, as that is an https url too, then load directly
	if proxy_url then
		if preferred_image_url then
			return {
				_proxied_url(proxy_url, preferred_image_url),
				_proxied_url(proxy_url, image_url),
				preferred_image_url,
				image_url,
				fallback_image_url,
			}
		end

		return {
			_proxied_url(proxy_url, image_url),
			image_url,
			fallback_image_url,
		}
	end

	if preferred_image_url then
		return {
			preferred_image_url,
			image_url,
			fallback_image_url,
		}
	end

	return {
		image_url,
		fallback_image_url,
	}
end

--- Turns a typed worker address into a base url the paths are appended to.
-- Both `my-worker.workers.dev` and `https://my-worker.workers.dev/` work.
-- string: setting typed address
-- treturn: ?string base url, nil to use the built-in deployment
local function _worker_base_url(setting)
	local base_url = string_match(setting, "^%s*(.-)%s*$")

	if base_url == "" then
		return nil
	end

	local _, scheme_end = string_find(base_url, "://", 1, true)

	if not scheme_end then
		base_url = "https://" .. base_url
		scheme_end = 8
	end

	-- The added paths start with "/", so a trailing one would double up
	base_url = string_match(base_url, "^(.-)/*$")

	if #base_url <= scheme_end then
		return nil
	end

	return base_url
end

--- A platform's profile lookup and /resize both come from the same worker deployment.
local steam_worker = {
	setting_id = "steam_worker_url",
	default_url = DEFAULT_STEAM_WORKER_URL,
	profile_path = "/",
}

local xbox_worker = {
	setting_id = "xbox_worker_url",
	default_url = DEFAULT_XBOX_WORKER_URL,
	profile_path = "/profiles/",
}

local psn_worker = {
	setting_id = "psn_worker_url",
	default_url = DEFAULT_PSN_WORKER_URL,
	profile_path = "/profiles/",
}

local WORKERS = {
	steam_worker,
	xbox_worker,
	psn_worker,
}

--- Resolves each worker's profile and /resize urls from the settings.
-- The profile url is part of the texture cache key, which every portrait load builds.
local function _cache_worker_urls()
	for i = 1, #WORKERS do
		local worker = WORKERS[i]
		local setting = mod:get(worker.setting_id)

		if type(setting) ~= "string" then
			setting = ""
		end

		-- Only re-parse when the setting actually changed
		if setting ~= worker.setting then
			local base_url = _worker_base_url(setting) or worker.default_url

			worker.setting = setting
			worker.profile_url = base_url .. worker.profile_path
			worker.resize_url = base_url .. "/resize?url="
		end
	end
end

--- Returns the avatar url in a Steam worker's answer.
-- ?tab: response backend response
-- treturn: ?string url to try first, nil without an avatar
-- treturn: ?string fallback url
local function _steam_image_url(response)
	local body = response and response.body
	local profile = body and body.profile
	local avatar_url = profile and profile.avatarFull

	if type(avatar_url) ~= "string" or avatar_url == "" then
		return nil
	end

	return _steam_avatar_urls(avatar_url)
end

--- Returns the gamerpic url in an Xbox worker's answer.
-- ?tab: response backend response
-- treturn: ?string url, nil without a gamerpic
local function _xbox_image_url(response)
	local body = response and response.body
	local gamerpic = body and body.gamerpic

	if type(gamerpic) ~= "string" or gamerpic == "" then
		return nil
	end

	return gamerpic
end

--- Returns the avatar url in a PlayStation worker's answer.
-- ?tab: response backend response
-- treturn: ?string url, nil without an avatar
local function _psn_image_url(response)
	local body = response and response.body
	local avatar = body and body.avatar

	if type(avatar) ~= "string" or avatar == "" then
		return nil
	end

	return avatar
end

--- Loads the first url that works, caches its texture and passes it to the callbacks.
-- The url loader remembers a failed url, so the next load skips to the fallback. If all fail, their references go back.
-- tab: image_urls urls to try in turn
-- int: index url to start with
-- string: cache_key texture cache key
-- tab: callbacks functions to call with the texture
local function _load_texture(image_urls, index, cache_key, callbacks)
	local image_url = image_urls[index]

	-- Public urls on third party CDNs, so don't attach the backend auth token
	Managers.url_loader
		:load_texture(image_url, false)
		:next(function(data)
			local entry = cache[cache_key]

			-- Another load of the same picture may have landed first. Keep its texture and give this reference back.
			if entry then
				Managers.url_loader:unload_texture(image_url)
			else
				entry = {
					texture = data.texture,
					image_url = image_url,
				}

				cache[cache_key] = entry
			end

			entry.requested = true

			local texture = entry.texture

			for i = 1, #callbacks do
				callbacks[i](texture)
			end
		end, function(_error)
			if image_urls[index + 1] then
				_load_texture(image_urls, index + 1, cache_key, callbacks)

				return
			end

			mod:info("Failed to load profile image '%s'", image_url)

			-- The loader forgets a failed url with its last reference, so give them back for the next load to try again
			for i = 1, index do
				Managers.url_loader:unload_texture(image_urls[i])
			end
		end)
		:catch(function(_error)
			mod:info("Failed to show profile image '%s'", image_url)
		end)
end

--- Returns a human player's PlayerInfo.
-- Other mods can pass a stand-in that only has a profile, as WeaponHunter does. It just keeps its portrait.
-- ?tab: player player or stand-in
-- treturn: ?tab PlayerInfo, nil for bots and stand-ins
function mod.player_info_for_player(player)
	if not player or type(player.is_human_controlled) ~= "function" or not player:is_human_controlled() then
		return
	end

	local data_service = Managers.data_service
	local social_service = data_service and data_service.social

	if not social_service then
		return
	end

	return social_service:_get_player_info_for_player(player)
end

--- Loads a player's profile picture from the texture cache, a running request or their platform's worker.
-- The platform of an account nobody asked about before only arrives with its first presence update, so retry once then.
-- tab: player_info player's PlayerInfo
-- func: cb called with the texture
-- bool: allow_retry whether to retry after the first presence update
-- ?bool: raw whether to skip the worker's /resize
local function _load_profile_image(player_info, cb, allow_retry, raw)
	local platform = player_info:platform()

	local xuid, url, get_image_url, resize_url

	if platform == "steam" then
		xuid = Application.hex64_to_dec(player_info:platform_user_id())
		url = steam_worker.profile_url .. xuid
		get_image_url = _steam_image_url
		resize_url = steam_worker.resize_url
	end

	if platform == "xbox" then
		xuid = Application.hex64_to_dec(player_info:platform_user_id())
		url = xbox_worker.profile_url .. xuid
		get_image_url = _xbox_image_url
		resize_url = xbox_worker.resize_url
	end

	-- PSN ids are already decimal. The worker only accepts 1-20 digits, so any other id sends no request.
	if platform == "psn" then
		local psn_account_id = player_info:platform_user_id()

		if type(psn_account_id) == "string" and #psn_account_id <= 20 and string_match(psn_account_id, "^%d+$") then
			url = psn_worker.profile_url .. psn_account_id
			get_image_url = _psn_image_url
			resize_url = psn_worker.resize_url
		end
	end

	if not (url and get_image_url) then
		if allow_retry and player_info:account_id() then
			player_info
				:first_update_promise()
				:next(function()
					_load_profile_image(player_info, cb, false, raw)
				end)
				:catch(function(_error)
					mod:info("Presence lookup failed, no profile image")
				end)

			return
		end

		mod:info("No profile image for platform '%s'", platform)

		return
	end

	-- Captured together, so a setting changed during the request can't put another size or background under this key
	local size = profile_picture_size
	local background = profile_picture_background
	local cache_key

	if raw then
		cache_key = url .. RAW_CACHE_SUFFIX
	else
		cache_key = url .. profile_picture_size_cache_suffix .. profile_picture_background_cache_suffix
	end

	local entry = cache[cache_key]

	if entry then
		entry.requested = true

		cb(entry.texture)

		return
	end

	local pending = pending_requests[cache_key]

	-- Join a running request for the same picture. A cancelled one never runs its handlers, so check it is still alive.
	if pending and pending.promise and pending.promise:is_pending() then
		local callbacks = pending.callbacks

		callbacks[#callbacks + 1] = cb

		return
	end

	local request = {
		callbacks = {
			cb,
		},
	}

	local promise = Managers.backend:url_request(url)

	-- A logout cancels this promise, but not the ones chained to it, which would then stay pending forever
	request.promise = promise
	pending_requests[cache_key] = request

	promise
		:next(function(profile_res)
			pending_requests[cache_key] = nil

			local image_url, fallback_image_url = get_image_url(profile_res)

			if not image_url then
				mod:info("No profile image in response from '%s'", url)

				return
			end

			local preferred_image_url

			if not raw then
				-- The workers only resize from the profile services' own hosts, so send the url the profile returned
				preferred_image_url = _resize_url(resize_url, fallback_image_url or image_url, size, background)
			elseif platform == "xbox" then
				preferred_image_url = _xbox_sized_image_url(image_url)
			end

			_load_texture(_image_urls(preferred_image_url, image_url, fallback_image_url), 1, cache_key, request.callbacks)
		end)
		:catch(function(_error)
			pending_requests[cache_key] = nil

			mod:info("Failed to request profile from '%s'", url)
		end)
end

--- Loads a player's profile picture and passes the texture to a callback.
-- Surfaces pass whatever they hold, so anything that isn't a PlayerInfo stops here instead of erroring in a hook.
-- ?tab: player_info player's PlayerInfo
-- func: cb called with the texture, right away if it is cached
-- ?bool: raw whether to load the avatar as it is, not resized into the 90x100 portrait slot
function mod.load_profile_image(player_info, cb, raw)
	if not player_info or type(player_info.platform) ~= "function" then
		return
	end

	_load_profile_image(player_info, cb, true, raw)
end

--- Puts a profile picture into a portrait's icon slot, where vanilla feeds the character render.
-- That keeps the equipped frame around it, and the panel's tint, shadowing and fades.
-- ?tab: widget portrait widget
-- string: style_id style id of the portrait pass
-- param: texture profile picture
function mod.apply_profile_image(widget, style_id, texture)
	local style = widget and widget.style[style_id]

	if not style then
		return
	end

	local material_values = style.material_values

	material_values.use_placeholder_texture = 0
	material_values.rows = 1
	material_values.columns = 1
	material_values.grid_index = 0
	material_values.texture_icon = texture
	widget.dirty = true
end

--- Kept out of the settings lookup path. Changed in place, as the integrations hold a reference to it.
local location_enabled = {}

mod.location_enabled = location_enabled

local LOCATION_SETTING_IDS = {
	player_hud = "location_player_hud",
	social_menu = "location_social_menu",
	lobby = "location_lobby",
	end_screen = "location_end_screen",
	party_finder = "location_party_finder",
	inventory = "location_inventory",
}

--- Caches which locations show profile pictures.
local function _cache_location_settings()
	for location, setting_id in pairs(LOCATION_SETTING_IDS) do
		-- A setting that was never written stays enabled, so an update keeps the current behavior
		location_enabled[location] = mod:get(setting_id) ~= false
	end
end

_cache_location_settings()
_cache_profile_picture_size()
_cache_profile_picture_background()
_cache_portrait_frames()
_cache_worker_urls()

local PLAYER_PANEL_SETTING_IDS = {
	portrait_frames = true,
	profile_picture_size = true,
	profile_picture_background = true,
}

--- Caches the settings again and applies the portrait settings to the HUD panels on screen.
-- The other views only pick up a change the next time they load a portrait.
-- string: setting_id changed setting
mod.on_setting_changed = function(setting_id)
	_cache_location_settings()
	_cache_profile_picture_size()
	_cache_profile_picture_background()
	_cache_portrait_frames()
	_cache_worker_urls()

	if PLAYER_PANEL_SETTING_IDS[setting_id] then
		mod.refresh_player_panels()
	end
end

--- Merges the HUD portrait layers, as the hooks that keep them in step stop with the mod.
mod.on_disabled = function()
	mod.merge_player_panel_layers()
end

--- Returns the profile pictures the notification feed still shows.
-- The feed doesn't count down on the loading screen, so a notification can outlast it and draw its picture again.
-- treturn: tab set of textures
local function _notification_textures()
	local textures = {}
	local ui_manager = Managers.ui
	local constant_elements = ui_manager and ui_manager:ui_constant_elements()
	local notification_feed = constant_elements and constant_elements:element("ConstantElementNotificationFeed")
	local notifications = notification_feed and notification_feed._notifications

	if not notifications then
		return textures
	end

	for i = 1, #notifications do
		local notification = notifications[i]
		local texture = notification and notification.profile_picture_texture

		if texture then
			textures[texture] = true
		end
	end

	return textures
end

--- Releases the pictures nothing asked for since the last loading screen.
-- Releasing destroys a texture even while a widget draws it, so wait until the views that showed it are gone.
local function _release_unrequested_textures()
	local url_loader = Managers.url_loader

	if not url_loader then
		return
	end

	local notification_textures = _notification_textures()
	local num_released = 0
	local num_kept = 0

	for cache_key, entry in pairs(cache) do
		if entry.requested or notification_textures[entry.texture] then
			entry.requested = false
			num_kept = num_kept + 1
		else
			-- Dropped before the release, so a reload or an error can't give the same reference back twice
			cache[cache_key] = nil

			url_loader:unload_texture(entry.image_url)

			num_released = num_released + 1
		end
	end

	mod:info("Released %d unused profile pictures, kept %d", num_released, num_kept)
end

--- Releases unused pictures when a loading screen starts, which is before the pre-mission lobby opens.
-- string: status `enter` or `exit`
-- string: state_name game state
mod.on_game_state_changed = function(status, state_name)
	if status == "enter" and state_name == "StateLoading" then
		_release_unrequested_textures()
	end
end

mod:io_dofile("ProfilePictures/scripts/mods/ProfilePictures/PlayerPanel")
mod:io_dofile("ProfilePictures/scripts/mods/ProfilePictures/NotificationFeed")
mod:io_dofile("ProfilePictures/scripts/mods/ProfilePictures/SocialMenu")
mod:io_dofile("ProfilePictures/scripts/mods/ProfilePictures/Lobby")
mod:io_dofile("ProfilePictures/scripts/mods/ProfilePictures/EndScreen")
mod:io_dofile("ProfilePictures/scripts/mods/ProfilePictures/GroupFinder")
mod:io_dofile("ProfilePictures/scripts/mods/ProfilePictures/Inventory")
