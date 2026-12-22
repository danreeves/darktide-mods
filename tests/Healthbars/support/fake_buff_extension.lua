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
--   (buff.lua:448-453, 637-674, 915-921). duration_progress gives a template's duration_func
--   instead of the progress, and with inverse_duration_progress 1 minus it (buff.lua:637-648), so
--   for those templates it is not the raw _duration_progress. A proc buff overrides
--   duration_progress (proc_buff.lua:107-118): a template's duration_func first, else its stand-in
--   returns the real progress while its raw _duration_progress stays 1.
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
--                    _duration_progress, _start_time, _finished, _infinite_duration_enabled,
--                    _next_interval_t, _duration_bonus_multiplier) | "raw_only" (buffs without
--                    methods)
--   hide_fields    = true: the extension has no _buffs, _stacking_buffs or _keywords fields (only
--                    the methods reach them)
--   delay_keywords = true: an added buff's keywords appear one update late, as for a buff added
--                    after the buff extension's update in that frame
--   expire         = false: a buff whose duration ran out stays, at progress 0, until the test
--                    removes it (scripted scenarios step through progress values this way)
--   timing         = "game": the buffs keep time as the game's do (below); without it they keep the
--                    values the test sets, as before
--   is_server      = false: the extension's _is_server (buff_extension_base.lua:41-44, on every buff
--                    extension), true by default, as a host's
--   random         = a function returning a number in [0, 1), for what a game-timing buff draws: a
--                    {min, max} interval and a frame offset (interval_buff.lua:7-28); a fixed generator
--                    by default
--   fixed_time_step = the fixed step a frame offset counts (default 1 / 52: state_gameplay.lua:32-34
--                    with default_game_parameters.lua:17's tick rate)
--
-- The test drives it with add, remove, set_stacks, set_progress, set_condition, set_context, clear,
-- refresh, add_duration, set_keyword and update(t, dt). Of these, refresh and add_duration are the
-- game's refresh_duration_of_stacking_buff and add_duration_of_stacking_buff; the others are not game
-- methods.
--
-- In both modes a buff has the game's duration(), finished(), _finished and
-- _infinite_duration_enabled, and an interval buff (class_name "interval_buff") also
-- _next_interval_t and _duration_bonus_multiplier (buff.lua:82-118; interval_buff.lua:17-28):
-- * duration() (buff.lua:579-596; interval_buff.lua:50-54): the template's duration (times the
--   stacks with duration_per_stack) plus _template_data.extra_duration, times the burning-duration
--   multiplier of an interval buff; nil without either. add(name, t, count, burning_duration) gives
--   a new instance of an interval buff with the burning keyword the multiplier of an owner with that
--   burning_duration stat (interval_buff.lua:72-118: 1 + (stat - 1); 1 without an owner); the game
--   fixes it at the instance's creation. Without extra_duration or a multiplier, duration() is the
--   template's, bit for bit, and so is the progress the default mode keeps.
-- * finished() (buff.lua:399-401; interval_buff.lua:56-64): _finished, but always false for a
--   template with interval_stack_removal, which drains a stack a tick instead.
-- * refresh(name, t) and an application that refreshes move the start time, which clears _finished
--   for a template with a duration (buff.lua:680-700). refresh errors without an instance, as the
--   game's does (buff_extension_base.lua:646-651); so does add_duration (:653-657, buff.lua:598-623).
-- * set_keyword(keyword, on) holds a keyword in _keywords from now on, through every rebuild, as a
--   buff granting it would. No game file grants the two infinite keywords at 1.14.3, which pause
--   flamer_assault and holy (the fixture's conditional_infinite_duration_func).
-- In the default mode _next_interval_t is the start time plus the first interval (0 with
-- start_interval_on_apply, the mean of a {min, max} interval), kept with the start time and never
-- ticking; nothing drains, and update(t) sets _finished once t passes the duration.
--
-- With timing = "game" (game 1.14.3, scripts/extension_systems/buff/), the expire option aside:
-- * add follows a minion's add_internally_controlled_buff (minion_buff_extension.lua:266-283): a
--   client adds nothing; at the stack cap (max_stacks_cap, or max_stacks as BuffTemplates gives a
--   template without one, buff_templates.lua:15-17) an application adds no stack and moves the start
--   with refresh_duration_on_stack or refresh_start_time_on_stack (_check_max_stacks_cap,
--   buff_extension_base.lua:614-644); below it a stack add moves it with either or with
--   refresh_duration_on_stacks_increased (_add_buff, :484-565). A new interval buff's
--   _next_interval_t is its start plus its first interval and frame offset (interval_buff.lua:17-28).
-- * update(t, dt) is the minion's (minion_buff_extension.lua:100-105): every buff in order, its
--   duration (buff.lua:29-62: a template whose conditional_infinite_duration_func holds moves its
--   start by dt, after a first step back to 0.1 s before now, and sets _infinite_duration_enabled;
--   then the progress, and _finished once t is past the start plus the duration) and, for an
--   interval buff, its tick (interval_buff.lua:30-48: in the first frame with _next_interval_t < t,
--   a finished template with interval_stack_removal flags a stack, and the next tick is due an
--   interval after this frame's t, so each tick drifts by up to a frame); then, on a server, a
--   finished buff loses every stack and a flagged one a stack (_remove_finished_buffs and
--   _remove_buff, buff_extension_base.lua:221-234, 689-752; one index per stack); a client removes
--   nothing itself (minion_buff_extension.lua:393-401) and only clears the flag; then the keywords
--   are rebuilt (buff_extension_base.lua:380-404). dt defaults to t minus the last update's t.
-- * rpc_add_buff, rpc_add_buff_with_stacks and rpc_remove_buff are a client's handlers
--   (buff_extension_base.lua:1468-1515): an add at the arrival's time without the cap check, a
--   stack less of the instance the server named. Fake.pair (below) calls them.

local Fake = {}

local Ext = {}

Ext.__index = Ext

local function count(calls, name)
	calls[name] = (calls[name] or 0) + 1
end

-- Buffs keep their state in buff.__d ({ template, stacks, start, progress, condition, data,
-- context, calls, finished, infinite, interval, multiplier, first, next_t, flagged }); the raw fields
-- are copies of it, written after every change (sync), except _template_data and _template_context,
-- which are d.data and d.context themselves (sync writes the stack count into d.context). So a test
-- may remove a raw field and the methods still answer.
local Buff = {}

-- The instance's duration (buff.lua:579-596, interval_buff.lua:50-54); see the header.
local function duration_of(d)
	local template = d.template
	local duration = template.duration

	if duration and template.duration_per_stack then
		duration = duration * d.stacks
	end

	local extra = d.data.extra_duration

	if extra then
		duration = (duration or 0) + extra
	end

	if d.interval then
		return duration and duration * d.multiplier or nil
	end

	return duration
end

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

-- buff.lua:637-648.
function Buff:duration_progress()
	local d = self.__d

	count(d.calls, "buff:duration_progress")

	local template = d.template
	local progress = d.progress
	local duration_func = template.duration_func

	if duration_func then
		progress = duration_func(d.data, d.context)
	end

	return template.inverse_duration_progress and 1 - progress or progress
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

function Buff:duration()
	local d = self.__d

	count(d.calls, "buff:duration")

	return duration_of(d)
end

function Buff:finished()
	local d = self.__d

	count(d.calls, "buff:finished")

	if d.interval and d.template.interval_stack_removal then
		return false
	end

	return d.finished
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

-- A number in [0, 1) from a Park-Miller generator, for a game-timing extension without `random`.
local function new_random(seed)
	local state = seed % 2147483646 + 1

	return function()
		state = state * 48271 % 2147483647

		return (state - 1) / 2147483646
	end
end

-- An interval as interval_buff.lua:7-15 draws it: the number, or a uniform draw from {min, max}.
local function draw_interval(ext, interval)
	if type(interval) == "table" then
		return interval[1] + ext._random() * (interval[2] - interval[1])
	end

	return interval
end

-- The burning-duration multiplier of a new interval buff (interval_buff.lua:66-118) whose owner has
-- the burning_duration stat `stat` (nil: no owner): only a template with the burning keyword gets it.
local function multiplier_of(template, stat)
	if stat == nil then
		return 1
	end

	local keywords = template.keywords

	for i = 1, keywords and #keywords or 0 do
		if keywords[i] == "burning" then
			return 1 + (stat - 1)
		end
	end

	return 1
end

local function new_buff(ext, template, t, burning_duration)
	local interval = template.class_name == "interval_buff"
	local d = {
		template = template,
		stacks = 1,
		start = t,
		progress = 1,
		condition = false,
		data = {},
		context = { stack_count = 1 },
		calls = ext.calls,
		finished = false,
		infinite = false,
		interval = interval,
		multiplier = interval and multiplier_of(template, burning_duration) or nil,
		-- The first interval, without a frame offset: the default mode's _next_interval_t is the start
		-- plus this.
		first = false,
		next_t = false,
		flagged = false,
	}

	if interval then
		local first = template.interval

		if type(first) == "table" then
			first = (first[1] + first[2]) * 0.5
		end

		d.first = template.start_interval_on_apply and 0 or first or 0

		if ext._game then
			-- interval_buff.lua:17-28: the frame offset is drawn first, then a {min, max} interval.
			local offset = template.start_with_frame_offset and
				ext._fixed_time_step * (1 + math.floor(ext._random() * 9)) or 0
			local first_interval = template.start_interval_on_apply and 0 or draw_interval(ext, template.interval)

			d.next_t = t + first_interval + offset
		end
	end

	if ext._game then
		d.context.buff_extension = ext.__keyword_reader
	end

	local buff = setmetatable({ __d = d }, ext._variant == "raw_only" and RAW_ONLY or CLASS_OF[template.class_name] or Buff)

	if ext._variant ~= "methods_only" then
		buff._template = template
		buff._template_name = template.name
		buff._template_context = d.context
		buff._template_data = d.data
		buff._duration_progress = 1
		buff._start_time = t
		buff._finished = false
		buff._infinite_duration_enabled = false

		if interval then
			buff._duration_bonus_multiplier = d.multiplier
			buff._next_interval_t = d.next_t or t + d.first
		end
	end

	return buff
end

local ProcBuff = setmetatable({}, { __index = Buff })

ProcBuff.__index = ProcBuff
CLASS_OF.proc_buff = ProcBuff

-- proc_buff.lua:107-118, for a template with a duration: its duration_func, else the progress (which
-- the stand-in does not keep in _duration_progress, see sync).
function ProcBuff:duration_progress()
	local d = self.__d

	count(d.calls, "buff:duration_progress")

	local duration_func = d.template.duration_func

	if duration_func then
		return duration_func(d.data, d.context)
	end

	return d.progress
end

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

	if rawget(buff, "_finished") ~= nil then
		buff._finished = d.finished
		buff._infinite_duration_enabled = d.infinite
	end

	if rawget(buff, "_next_interval_t") ~= nil then
		buff._next_interval_t = d.next_t or d.start + d.first
	end
end

-- Buff.set_start_time (buff.lua:680-700).
local function set_start(d, t)
	d.start = t

	if d.template.duration then
		d.finished = false
	end
end

function Fake.new(options)
	options = options or {}

	assert(options.templates, "fake_buff_extension: options.templates is required")

	assert(options.timing == nil or options.timing == "game", "fake_buff_extension: timing is nil or \"game\"")

	local buffs, stacking, keywords = {}, {}, {}
	local ext = setmetatable({
		calls = {},
		_is_server = options.is_server ~= false,
		_templates = options.templates,
		_variant = options.variant,
		_delay_keywords = options.delay_keywords == true,
		_expire = options.expire ~= false,
		_skip_next_rebuild = false,
		_game = options.timing == "game",
		_random = options.random or new_random(1),
		_fixed_time_step = options.fixed_time_step or 1 / 52,
		_last_t = false,
		__buffs = buffs,
		__stacking = stacking,
		__keywords = keywords,
		-- Keywords set_keyword holds through the rebuilds.
		__held = {},
		-- What a game-timing buff's template context names as its buff_extension: the keywords
		-- without counting a call, for the templates' conditional_infinite_duration_func.
		__keyword_reader = false,
		-- Set by Fake.pair on its server: called with each buff whose stack count went up or down by
		-- an add or a removal (not by a refresh at the cap).
		__on_add = false,
		__on_remove = false,
	}, Ext)

	ext.__keyword_reader = {
		has_keyword = function(_, keyword)
			return not not keywords[keyword]
		end,
	}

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

	for k in pairs(self.__held) do
		keywords[k] = true
	end
end

local function remove_instance(self, buff)
	local on_remove = self.__on_remove

	if on_remove then
		on_remove(buff)
	end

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

-- A new instance of `template` at time t, in the lists.
local function add_instance(self, template, t, burning_duration)
	local buff = new_buff(self, template, t, burning_duration)
	local buffs = self.__buffs

	buffs[#buffs + 1] = buff

	if template.max_stacks then
		self.__stacking[template.name] = buff
	end

	return buff
end

-- `count` applications of template `name` at time t (default 1); `burning_duration` is the owner's
-- stat for a new interval buff's multiplier (see the header). In the game timing, as a minion's
-- add_internally_controlled_buff (see the header).
function Ext:add(name, t, count_, burning_duration)
	local template = self:_template_of(name)

	if self._game then
		if not self._is_server then
			return
		end

		local cap = template.max_stacks_cap or template.max_stacks
		local on_add = self.__on_add

		for _ = 1, count_ or 1 do
			local existing = template.max_stacks and self.__stacking[name]
			local added

			if existing then
				local d = existing.__d

				if d.stacks == cap then
					if template.refresh_duration_on_stack or template.refresh_start_time_on_stack then
						set_start(d, t)
					end
				else
					d.stacks = d.stacks + 1

					if template.refresh_duration_on_stack or template.refresh_start_time_on_stack or
						template.refresh_duration_on_stacks_increased then
						set_start(d, t)
					end

					added = existing
				end

				sync(existing)
			else
				added = add_instance(self, template, t, burning_duration)
			end

			if added and on_add then
				on_add(added, t, burning_duration)
			end
		end
	else
		for _ = 1, count_ or 1 do
			local existing = template.max_stacks and self.__stacking[name]

			if existing then
				local d = existing.__d
				local cap = template.max_stacks_cap

				if not (cap and d.stacks == cap) then
					d.stacks = d.stacks + 1
				end

				if template.refresh_duration_on_stack then
					set_start(d, t)
				end

				sync(existing)
			else
				add_instance(self, template, t, burning_duration)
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

			if self.__on_remove then
				self.__on_remove(buff)
			end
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
			local duration = duration_of(d)

			if duration then
				set_start(d, t - (1 - progress) * duration)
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

-- The game timing's update (see the header).
local function update_game(self, t, dt)
	local buffs = self.__buffs

	for i = 1, #buffs do
		local buff = buffs[i]
		local d = buff.__d
		local template = d.template
		local duration = duration_of(d)

		-- buff.lua:29-62 (a minion has no player).
		if duration then
			local infinite = template.conditional_infinite_duration_func

			if infinite and infinite(template, d.data, d.context, t, dt) then
				local adjusted_start_time = d.start + dt

				if not d.infinite then
					local current_time_passed = math.min(t - d.start, duration)

					adjusted_start_time = t - math.max(current_time_passed - 0.1, 0)
					d.infinite = true
				end

				set_start(d, adjusted_start_time)
			elseif d.infinite then
				d.infinite = false
			end

			local start_time = d.start
			local progress = (duration - (t - start_time)) / duration

			-- math.clamp01 (scripts/foundation/utilities/math.lua).
			d.progress = progress > 1 and 1 or progress < 0 and 0 or progress

			if t > start_time + duration then
				d.finished = true
			end
		end

		-- interval_buff.lua:30-48 (the interval_func, the damage, left out).
		if d.interval and d.next_t < t then
			if d.finished and template.interval_stack_removal then
				d.flagged = true
			end

			d.next_t = t + draw_interval(self, template.interval)
		end

		sync(buff)
	end

	-- _remove_finished_buffs (buff_extension_base.lua:221-234): every index of a finished buff, one
	-- per stack, removes a stack; a flagged buff loses one, and its flag goes unless that was its last
	-- stack. Only a server removes (minion_buff_extension.lua:393-401).
	local i = 1

	while buffs[i] do
		local buff = buffs[i]
		local d = buff.__d
		local finished = d.finished and not (d.interval and d.template.interval_stack_removal)
		local removed = false

		if finished or d.flagged then
			local last = d.stacks == 1

			if self._is_server then
				if finished or last then
					local on_remove = self.__on_remove

					for _ = 2, on_remove and d.stacks or 1 do
						on_remove(buff)
					end

					remove_instance(self, buff)
					removed = true
				else
					d.stacks = d.stacks - 1

					if self.__on_remove then
						self.__on_remove(buff)
					end
				end
			end

			if not last and not finished then
				d.flagged = false
			end

			if not removed then
				sync(buff)
			end
		end

		if not removed then
			i = i + 1
		end
	end
end

-- The minion's update at time t; dt (the game timing) defaults to t minus the last update's t.
function Ext:update(t, dt)
	if self._game then
		update_game(self, t, dt or t - (self._last_t or t))
		self._last_t = t
	else
		local buffs = self.__buffs
		local i = 1

		while buffs[i] do
			local buff = buffs[i]
			local d = buff.__d
			local duration = duration_of(d)

			if duration then
				local progress = (duration - (t - d.start)) / duration

				d.progress = progress > 1 and 1 or progress < 0 and 0 or progress

				if t > d.start + duration then
					d.finished = true
				end

				sync(buff)
			end

			if duration and self._expire and t > d.start + duration then
				remove_instance(self, buff)
			else
				i = i + 1
			end
		end
	end

	if self._skip_next_rebuild then
		self._skip_next_rebuild = false
	else
		self:rebuild_keywords()
	end
end

-- refresh_duration_of_stacking_buff (buff_extension_base.lua:646-651): the start moves, no stack, no
-- RPC; an error without an instance, as the game's.
function Ext:refresh(name, t)
	local buff = self.__stacking[name]

	if not buff then
		error("fake_buff_extension: refresh of " .. tostring(name) .. " without an instance", 2)
	end

	set_start(buff.__d, t)
	sync(buff)
end

-- add_duration_of_stacking_buff (buff_extension_base.lua:653-657, buff.lua:598-623): the instance's
-- extra_duration, nil again at 0; no RPC for a minion.
function Ext:add_duration(name, amount)
	local buff = self.__stacking[name]

	if not buff then
		error("fake_buff_extension: add_duration of " .. tostring(name) .. " without an instance", 2)
	end

	local data = buff.__d.data
	local extra = (data.extra_duration or 0) + amount

	data.extra_duration = extra ~= 0 and extra or nil
end

-- Holds `keyword` in the keywords (on) or lets it go (off), from now on.
function Ext:set_keyword(keyword, on)
	self.__held[keyword] = on and true or nil
	self.__keywords[keyword] = on and true or nil

	if not on then
		self:rebuild_keywords()
	end
end

-- A client's RPC handlers (buff_extension_base.lua:1468-1515): _add_buff at the arrival's time t,
-- without the cap check (the server sent one message per stack it added), and a stack less of the
-- instance the server named. Each returns the client's instance. `burning_duration` is what the
-- client's copy reads from the owner (interval_buff.lua:72-118): another player's husk has no stats
-- (player_husk_buff_extension.lua:88-90), so pass nil for them.
function Ext:rpc_add_buff(name, t, burning_duration)
	local template = self:_template_of(name)
	local existing = template.max_stacks and self.__stacking[name]

	if existing then
		local d = existing.__d

		d.stacks = d.stacks + 1

		if template.refresh_duration_on_stack or template.refresh_start_time_on_stack or
			template.refresh_duration_on_stacks_increased then
			set_start(d, t)
		end

		sync(existing)

		return existing
	end

	return add_instance(self, template, t, burning_duration)
end

function Ext:rpc_add_buff_with_stacks(name, stacks, t, burning_duration)
	local buff

	for _ = 1, stacks do
		buff = self:rpc_add_buff(name, t, burning_duration)
	end

	return buff
end

function Ext:rpc_remove_buff(buff)
	local d = buff.__d

	if d.stacks > 1 then
		d.stacks = d.stacks - 1
		sync(buff)
	else
		for i = 1, #self.__buffs do
			if self.__buffs[i] == buff then
				remove_instance(self, buff)

				break
			end
		end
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

-- The pair --------------------------------------------------------------------------------------------
--
-- Fake.pair(options): one minion's buffs on a host (pair.server, _is_server true) and on a client
-- (pair.client, _is_server false), both in the game timing, and the RPCs between them
-- (minion_buff_extension.lua:33-74, 393-441; buff_extension_base.lua:614-657, 1468-1515):
-- * one rpc_add_buff for every stack the server adds (the first makes the instance), none for an
--   application at the cap, refresh or add_duration, which renew the server's copy alone;
-- * one rpc_remove_buff for every stack the server removes, by its update (a finished buff, a drained
--   stack) or by remove;
-- * on hot_join(t), a new client: the messages in flight are lost to it, and the server sends every
--   instance, rpc_add_buff for one stack and rpc_add_buff_with_stacks for more
--   (MinionBuffExtension.hot_join_sync), so every copy starts at its arrival;
-- * set_keyword: the keyword on the server now and on the client as a message, as a buff granting it
--   would reach it.
-- Each message is due `latency` plus its own draw in [0, jitter] seconds after it is sent, and
-- arrives in order (never before an earlier one). update(t, dt) runs the server's update, delivers
-- every message due by t to the client at t (a client's RPCs come before its extensions' update,
-- gameplay_state_run.lua:78-96; the copy starts at that frame's time), then runs the client's
-- update. The client's copy of an instance takes a burning multiplier only from an application of
-- the client's own player (`own`); another player's husk has no stats
-- (player_husk_buff_extension.lua:88-90).
--
-- report(profile, t, damage, result, lost, type, attacker, more): the server reports a hit on the
-- minion, which every client gets (attack.lua:391-396; attack_report_manager.lua:69-99, 211-242); more:
-- { crit, weakspot, enemy } or nil. The reports are a stream of their own, in order among themselves:
-- they wait while a player's connection is congested and the buff messages do not, so either may arrive
-- first. Each is due `latency` plus its own draw in [0,
-- report_jitter] seconds after it is sent, and one in `report_loss` (a share) never arrives, a stand-in
-- for one the mod skips. update hands each to pair.on_report(report, t), report = { profile, damage,
-- result, sent, type, attacker, crit, weakspot, enemy }, after the frame's buff messages; a hot join loses those in flight.
--
-- Options: templates (required), latency (0), jitter (0), report_jitter (jitter's), report_loss (0),
-- seed (1: the jitter's generator, and each extension's own for its draws), and any Fake.new option
-- for both extensions (variant, ...). pair.sent lists every buff message: { kind, name, sent, due,
-- stacks }.

local Pair = {}

Pair.__index = Pair

local function copy_options(options, is_server, seed)
	local result = {}

	for k, v in pairs(options) do
		result[k] = v
	end

	result.timing = "game"
	result.is_server = is_server
	result.random = new_random(seed)

	return result
end

function Fake.pair(options)
	assert(options and options.templates, "fake_buff_extension: options.templates is required")

	local seed = options.seed or 1
	local pair = setmetatable({
		options = options,
		latency = options.latency or 0,
		jitter = options.jitter or 0,
		report_jitter = options.report_jitter or options.jitter or 0,
		report_loss = options.report_loss or 0,
		on_report = false,
		reports = {},
		last_report_due = -math.huge,
		_random = new_random(seed * 7 + 3),
		-- The reports' own, so that they change no buff message's delay.
		_report_random = new_random(seed * 19 + 11),
		_seed = seed,
		_joins = 0,
		queue = {},
		sent = {},
		last_due = -math.huge,
		now = 0,
		-- Server instance -> the client's instance, and -> what its first application's owner gave
		-- the client's copy (own player: its burning_duration; another player: nil).
		_copy_of = {},
		_owner_of = {},
		_own = false,
	}, Pair)

	pair.server = Fake.new(copy_options(options, true, seed * 11 + 5))
	pair.client = Fake.new(copy_options(options, false, seed * 13 + 7))
	pair.server.__on_add = function(buff, t, burning_duration)
		local d = buff.__d

		if d.stacks == 1 then
			pair._owner_of[buff] = pair._own and burning_duration or nil
		end

		pair:_send("rpc_add_buff", buff, 1, pair._own and burning_duration or nil)
	end
	pair.server.__on_remove = function(buff)
		pair:_send("rpc_remove_buff", buff, 1)
	end

	return pair
end

function Pair:_send(kind, buff, stacks, burning_duration, keyword, on)
	local due = self.now + self.latency + self._random() * self.jitter

	if due < self.last_due then
		due = self.last_due
	end

	self.last_due = due

	local message = { kind = kind, buff = buff, name = buff and buff.__d.template.name or keyword, stacks = stacks,
		burning_duration = burning_duration, sent = self.now, due = due, on = on }

	self.queue[#self.queue + 1] = message
	self.sent[#self.sent + 1] = message
end

-- `count` applications on the server at t, as add_internally_controlled_buff; `own`: by the
-- client's own player; `offset`: seconds the server's buff starts after t, as a flamer or a shotgun
-- shell starts it (action_shoot_flamer_gas.lua:398, action_shoot_flamer_gas_burst.lua:340,
-- action_shoot_pellets.lua:766), while its messages leave at t.
function Pair:add(name, t, count, burning_duration, own, offset)
	self.now = t
	self._own = own and true or false
	self.server:add(name, t + (offset or 0), count, burning_duration)
	self._own = false
end

function Pair:refresh(name, t)
	self.now = t
	self.server:refresh(name, t)
end

function Pair:add_duration(name, amount, t)
	self.now = t or self.now
	self.server:add_duration(name, amount)
end

function Pair:remove(name, count, t)
	self.now = t or self.now
	self.server:remove(name, count)
end

-- A hit's report (see above). `lost`: this one never arrives.
function Pair:report(profile, t, damage, result, lost, attack_type, attacker, more)
	local due = math.max(t + self.latency + self._report_random() * self.report_jitter, self.last_report_due)
	local dropped = self._report_random() < self.report_loss

	self.last_report_due = due

	if not dropped and not lost then
		self.reports[#self.reports + 1] = { profile = profile, damage = damage, result = result, sent = t, due = due,
			type = attack_type, attacker = attacker, crit = more and more.crit, weakspot = more and more.weakspot,
			enemy = more and more.enemy }
	end
end

function Pair:set_keyword(keyword, on, t)
	self.now = t or self.now
	self.server:set_keyword(keyword, on)
	self:_send("keyword", nil, 0, nil, keyword, on)
end

function Pair:_deliver(t)
	local queue = self.queue
	local client = self.client
	local n = 0

	while queue[n + 1] and queue[n + 1].due <= t do
		n = n + 1

		local m = queue[n]

		if m.kind == "rpc_add_buff" or m.kind == "rpc_add_buff_with_stacks" then
			self._copy_of[m.buff] = client:rpc_add_buff_with_stacks(m.name, m.stacks, t, m.burning_duration)
		elseif m.kind == "rpc_remove_buff" then
			local copy = self._copy_of[m.buff]

			if copy then
				client:rpc_remove_buff(copy)
			end
		else
			client:set_keyword(m.name, m.on)
		end
	end

	if n > 0 then
		table.remove(queue, 1)

		for _ = 2, n do
			table.remove(queue, 1)
		end
	end
end

-- One frame at time t: the server's update, the messages due by t, the client's update.
function Pair:update(t, dt)
	self.now = t
	self.server:update(t, dt)
	self:_deliver(t)
	self.client:update(t, dt)

	local reports = self.reports

	while reports[1] and reports[1].due <= t do
		self.on_report(table.remove(reports, 1), t)
	end
end

-- A client joins at t: a new pair.client, which gets every server instance, its stacks at once.
function Pair:hot_join(t)
	self.now = t
	self._joins = self._joins + 1
	self.queue, self.reports = {}, {}
	self._copy_of = {}
	self.client = Fake.new(copy_options(self.options, false, self._seed * 17 + self._joins))

	local held = self.server.__held

	for keyword in pairs(held) do
		self:_send("keyword", nil, 0, nil, keyword, true)
	end

	local buffs = self.server.__buffs

	for i = 1, #buffs do
		local buff = buffs[i]
		local stacks = buff.__d.stacks

		self:_send(stacks == 1 and "rpc_add_buff" or "rpc_add_buff_with_stacks", buff, stacks, self._owner_of[buff])
	end
end

-- Messages sent and not yet delivered.
function Pair:pending()
	return #self.queue
end

return Fake
