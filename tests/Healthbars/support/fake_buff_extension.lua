-- A minion's buff extension as a peer holds it, for the status indicator tests: the raw fields and
-- the methods the game has, with the minion's rules for adding, stacking, expiring and removing
-- buffs, built from the templates in fixtures/buff_templates.lua.
--
-- What it follows (game 1.14.1, scripts/extension_systems/buff/):
-- * _add_buff (buff_extension_base.lua:500-565) and _check_max_stacks_cap (:613-640): a template
--   with max_stacks has one instance in _buffs and _stacking_buffs, and a new application adds a
--   stack; at max_stacks_cap it only refreshes the start time. A template without max_stacks gets a
--   new instance every time. A refresh needs refresh_duration_on_stack.
-- * _remove_buff (:689-752): one stack less, and at the last stack the instance leaves _buffs
--   (table.remove) and _stacking_buffs; MinionBuffExtension._post_on_remove_buff
--   (minion_buff_extension.lua:249-254) then rebuilds _keywords at once.
-- * The minion's update (minion_buff_extension.lua:100-105): every buff's duration progress
--   (buffs/buff.lua:29-58: clamp01((duration - (t - start)) / duration), finished after the
--   duration), finished buffs removed, then _keywords rebuilt from every buff's constant keywords
--   and, while its condition holds, its conditional ones (_update_stat_buffs_and_keywords,
--   buff_extension_base.lua:380-404; buff.lua:869-902).
-- * The getters: buffs, keywords, current_stacks, buff_duration_progress, has_keyword,
--   has_any_keyword, has_buff_using_buff_template (buff_extension_base.lua:659-675, 818-831,
--   954-994) and the buff's template_name,
--   template, stack_count, duration_progress, start_time, template_data, template_context
--   (buff.lua:448-453, 637-674, 915-921). A proc buff overrides duration_progress
--   (proc_buff.lua:107-118): its stand-in returns the real progress while its raw _duration_progress
--   stays 1.
-- * A buff's template data and context (buff.lua:82-118): one table each per instance, the raw
--   _template_data and _template_context and what template_data() and template_context() return.
--   The context holds the stack count (stack_count) and whatever the test sets with set_context,
--   such as the source_unit a conditional switch reads (fixtures/buff_templates.lua's banner).
--
-- Every getter call is counted in ext.calls[name] ("buffs", "buff:stack_count", ...).
--
-- Options of Fake.new:
--   templates      = the `templates` map of fixtures/buff_templates.lua (required)
--   variant        = nil (raw fields and methods, as in the game) | "methods_only" (buffs without
--                    the raw fields _template, _template_name, _template_context, _template_data,
--                    _duration_progress, _start_time) | "raw_only" (buffs without methods)
--   hide_fields    = true: the extension has no _buffs, _stacking_buffs or _keywords fields (only
--                    the methods reach them)
--   delay_keywords = true: an added buff's keywords appear one update late, as for a buff added
--                    after the buff extension's update in that frame
--   expire         = false: a buff whose duration ran out stays, at progress 0, until the test
--                    removes it (scripted scenarios step through progress values this way)
--
-- The test drives it with add, remove, set_stacks, set_progress, set_condition, set_context, clear
-- and update(t). They are not game methods.

local Fake = {}

local Ext = {}

Ext.__index = Ext

local function count(calls, name)
	calls[name] = (calls[name] or 0) + 1
end

-- Buffs keep their state in buff.__d ({ template, stacks, start, progress, condition, data,
-- context, calls }); the raw fields are copies of it, written after every change (sync), except
-- _template_data and _template_context, which are d.data and d.context themselves (sync writes the
-- stack count into d.context). So a test may remove a raw field and the methods still answer.
local Buff = {}

Buff.__index = Buff

function Buff:template_name()
	local d = self.__d

	count(d.calls, "buff:template_name")

	return d.template.name
end

function Buff:template()
	local d = self.__d

	count(d.calls, "buff:template")

	return d.template
end

function Buff:stack_count()
	local d = self.__d

	count(d.calls, "buff:stack_count")

	return d.stacks
end

function Buff:duration_progress()
	local d = self.__d

	count(d.calls, "buff:duration_progress")

	return d.progress
end

function Buff:start_time()
	local d = self.__d

	count(d.calls, "buff:start_time")

	return d.start
end

function Buff:template_data()
	local d = self.__d

	count(d.calls, "buff:template_data")

	return d.data
end

function Buff:template_context()
	local d = self.__d

	count(d.calls, "buff:template_context")

	return d.context
end

function Buff:max_stacks()
	return self.__d.template.max_stacks
end

function Buff:max_stacks_cap()
	return self.__d.template.max_stacks_cap
end

-- Raw-only buffs: the fields, no methods.
local RAW_ONLY = {}

local CLASS_OF = {}

local function new_buff(ext, template, t)
	local d = {
		template = template,
		stacks = 1,
		start = t,
		progress = 1,
		condition = false,
		data = {},
		context = { stack_count = 1 },
		calls = ext.calls,
	}
	local buff = setmetatable({ __d = d }, ext._variant == "raw_only" and RAW_ONLY or CLASS_OF[template.class_name] or Buff)

	if ext._variant ~= "methods_only" then
		buff._template = template
		buff._template_name = template.name
		buff._template_context = d.context
		buff._template_data = d.data
		buff._duration_progress = 1
		buff._start_time = t
	end

	return buff
end

local ProcBuff = setmetatable({}, { __index = Buff })

ProcBuff.__index = ProcBuff
CLASS_OF.proc_buff = ProcBuff

local function sync(buff)
	local d = buff.__d

	d.context.stack_count = d.stacks

	if rawget(buff, "_duration_progress") ~= nil then
		-- A proc buff's raw progress is not what its method returns.
		buff._duration_progress = getmetatable(buff) == ProcBuff and 1 or d.progress
	end

	if rawget(buff, "_start_time") ~= nil then
		buff._start_time = d.start
	end
end

function Fake.new(options)
	options = options or {}

	assert(options.templates, "fake_buff_extension: options.templates is required")

	local buffs, stacking, keywords = {}, {}, {}
	local ext = setmetatable({
		calls = {},
		_templates = options.templates,
		_variant = options.variant,
		_delay_keywords = options.delay_keywords == true,
		_expire = options.expire ~= false,
		_skip_next_rebuild = false,
		__buffs = buffs,
		__stacking = stacking,
		__keywords = keywords,
	}, Ext)

	if not options.hide_fields then
		ext._buffs = buffs
		ext._stacking_buffs = stacking
		ext._keywords = keywords
	end

	return ext
end

function Ext:_template_of(name)
	local template = self._templates[name]

	if not template then
		error("fake_buff_extension: no template " .. tostring(name) .. " in fixtures/buff_templates.lua", 3)
	end

	return template
end

-- The game's getters ----------------------------------------------------------------------------------

function Ext:buffs()
	count(self.calls, "buffs")

	return self.__buffs
end

function Ext:keywords()
	count(self.calls, "keywords")

	return self.__keywords
end

function Ext:current_stacks(name)
	count(self.calls, "current_stacks")

	local buff = self.__stacking[name]

	return buff and buff.__d.stacks or 0
end

function Ext:buff_duration_progress(name)
	count(self.calls, "buff_duration_progress")

	local buff = self.__stacking[name]

	return buff and buff.__d.progress or 0
end

function Ext:has_keyword(keyword)
	count(self.calls, "has_keyword")

	return not not self.__keywords[keyword]
end

-- Whether a buff of the template is on (buff_extension_base.lua:818-831); the boss element scans its
-- grudge mark templates with it on every bar in every frame (hud_element_boss_health.lua:595-604).
function Ext:has_buff_using_buff_template(name)
	count(self.calls, "has_buff_using_buff_template")

	local buffs = self.__buffs

	for i = 1, #buffs do
		if buffs[i].__d.template.name == name then
			return true
		end
	end

	return false
end

function Ext:has_any_keyword(keywords)
	count(self.calls, "has_any_keyword")

	local active = self.__keywords

	for i = 1, #keywords do
		if active[keywords[i]] then
			return true
		end
	end

	return false
end

-- Driving it --------------------------------------------------------------------------------------------

function Ext:rebuild_keywords()
	local keywords = self.__keywords
	local buffs = self.__buffs

	for k in pairs(keywords) do
		keywords[k] = nil
	end

	for i = 1, #buffs do
		local d = buffs[i].__d
		local constant = d.template.keywords

		if constant then
			for j = 1, #constant do
				keywords[constant[j]] = true
			end
		end

		local conditional = d.template.conditional_keywords

		if conditional and d.condition then
			for j = 1, #conditional do
				keywords[conditional[j]] = true
			end
		end
	end
end

local function remove_instance(self, buff)
	local buffs = self.__buffs

	for i = 1, #buffs do
		if buffs[i] == buff then
			table.remove(buffs, i)

			break
		end
	end

	local d = buff.__d

	if d.template.max_stacks and self.__stacking[d.template.name] == buff then
		self.__stacking[d.template.name] = nil
	end

	self:rebuild_keywords()
end

-- `count` applications of template `name` at time t (default 1).
function Ext:add(name, t, count_)
	local template = self:_template_of(name)

	for _ = 1, count_ or 1 do
		local existing = template.max_stacks and self.__stacking[name]

		if existing then
			local d = existing.__d
			local cap = template.max_stacks_cap

			if not (cap and d.stacks == cap) then
				d.stacks = d.stacks + 1
			end

			if template.refresh_duration_on_stack then
				d.start = t
			end

			sync(existing)
		else
			local buff = new_buff(self, template, t)
			local buffs = self.__buffs

			buffs[#buffs + 1] = buff

			if template.max_stacks then
				self.__stacking[name] = buff
			end
		end
	end

	if self._delay_keywords then
		self._skip_next_rebuild = true
	end
end

-- `count` removals of one stack of template `name` (default 1); a template without stacks loses
-- its first instance.
function Ext:remove(name, count_)
	local template = self:_template_of(name)

	for _ = 1, count_ or 1 do
		local buff

		if template.max_stacks then
			buff = self.__stacking[name]
		else
			local buffs = self.__buffs

			for i = 1, #buffs do
				if buffs[i].__d.template == template then
					buff = buffs[i]

					break
				end
			end
		end

		if not buff then
			return
		end

		local d = buff.__d

		if d.stacks > 1 then
			d.stacks = d.stacks - 1
			sync(buff)
		else
			remove_instance(self, buff)
		end
	end
end

-- Sets a stacking template's stack count directly (0 removes it; a new instance starts at t).
function Ext:set_stacks(name, stacks, t)
	local template = self:_template_of(name)

	assert(template.max_stacks, "set_stacks: " .. name .. " does not stack")

	local buff = self.__stacking[name]

	if stacks <= 0 then
		if buff then
			remove_instance(self, buff)
		end

		return
	end

	if not buff then
		self:add(name, t)
		buff = self.__stacking[name]
	end

	buff.__d.stacks = stacks
	sync(buff)
end

-- Moves the start time of every instance of `name` so that its progress is p at time t; a
-- template without a duration keeps p as its progress.
function Ext:set_progress(name, progress, t)
	local template = self:_template_of(name)
	local buffs = self.__buffs

	for i = 1, #buffs do
		local d = buffs[i].__d

		if d.template == template then
			if template.duration then
				d.start = t - (1 - progress) * template.duration
			end

			d.progress = progress
			sync(buffs[i])
		end
	end
end

-- Whether the conditional keywords of `name`'s instances hold. They show at the next update.
function Ext:set_condition(name, on)
	local template = self:_template_of(name)
	local buffs = self.__buffs

	for i = 1, #buffs do
		if buffs[i].__d.template == template then
			buffs[i].__d.condition = on and true or false
		end
	end
end

function Ext:clear()
	local buffs = self.__buffs

	for i = #buffs, 1, -1 do
		buffs[i] = nil
	end

	for k in pairs(self.__stacking) do
		self.__stacking[k] = nil
	end

	self:rebuild_keywords()
end

-- Sets `key` of the template context of every instance of `name` (the raw _template_context and
-- what template_context() returns), as the game's BuffArgs fill it from an add's arguments
-- (buff_args.lua:31-35, 66-80), for example the source_unit of a banner's buff.
function Ext:set_context(name, key, value)
	local template = self:_template_of(name)
	local buffs = self.__buffs

	for i = 1, #buffs do
		local d = buffs[i].__d

		if d.template == template then
			d.context[key] = value
		end
	end
end

-- The minion's update at time t.
function Ext:update(t)
	local buffs = self.__buffs
	local i = 1

	while buffs[i] do
		local buff = buffs[i]
		local d = buff.__d
		local duration = d.template.duration

		if duration then
			local progress = (duration - (t - d.start)) / duration

			d.progress = progress > 1 and 1 or progress < 0 and 0 or progress
			sync(buff)
		end

		if duration and self._expire and t > d.start + duration then
			remove_instance(self, buff)
		else
			i = i + 1
		end
	end

	if self._skip_next_rebuild then
		self._skip_next_rebuild = false
	else
		self:rebuild_keywords()
	end
end

-- The instance of a stacking template, or the first one of another (for a test that edits fields).
function Ext:instance(name)
	local buffs = self.__buffs

	for i = 1, #buffs do
		if buffs[i].__d.template.name == name then
			return buffs[i]
		end
	end

	return nil
end

function Ext:reset_calls()
	for k in pairs(self.calls) do
		self.calls[k] = nil
	end
end

return Fake
