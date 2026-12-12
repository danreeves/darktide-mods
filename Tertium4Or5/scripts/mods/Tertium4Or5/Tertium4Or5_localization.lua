local Archetypes = require("scripts/settings/archetype/archetypes")

-- Bot terms follow the game's loc_bot_tag, Tertium its in-game spelling
local localization = {
	mod_name = {
		en = "Tertium 5... or 4",
		de = "Tertium 5... oder 4",
		es = "Tertium 5... o 4",
		fr = "Tertium 5... ou 4",
		it = "Tertium 5... o 4",
		ja = "テルティウム5人組…あるいは4人組",
		ko = "테르티움 5인조... 아니면 4인조",
		pl = "Tertium 5... albo 4",
		["pt-br"] = "Tertium 5... ou 4",
		ru = "Терциумская пятёрка... или четвёрка",
		["zh-cn"] = "特提恩五人组…或四人组",
		["zh-tw"] = "特提恩五人組…或四人組",
	},
	mod_description = {
		en = "We're the bloody Tertium 5... or 4, it doesn't matter!",
		de = "Wir sind die verdammten Tertium 5... oder 4, ist doch egal!",
		es = "¡Somos los malditos Tertium 5... o 4, qué más da!",
		fr = "On est les foutus Tertium 5... ou 4, peu importe !",
		it = "Siamo i dannati Tertium 5... o 4, che importa!",
		ja = "俺たちはテルティウム5人組…いや4人組だ、どっちでもいい！",
		ko = "우리가 바로 그 망할 테르티움 5인조... 아니 4인조, 아무튼 상관없어!",
		pl = "Jesteśmy cholerną Tertium 5... albo 4, co za różnica!",
		["pt-br"] = "Somos os malditos Tertium 5... ou 4, tanto faz!",
		ru = "Мы — чёртова Терциумская пятёрка... или четвёрка, какая разница!",
		["zh-cn"] = "我们是特提恩贼配军五人组…或者四人组，没区别！",
		["zh-tw"] = "我們是特提恩賊配軍五人組…或者四人組，沒區別！",
	},
	num_bots = {
		en = "Number of bots",
		de = "Anzahl der KI-Mitspieler",
		es = "Número de bots",
		fr = "Nombre de bots",
		it = "Numero di bot",
		ja = "ボットの数",
		ko = "봇 수",
		pl = "Liczba botów",
		["pt-br"] = "Número de bots",
		ru = "Количество ботов",
		["zh-cn"] = "机器人数量",
		["zh-tw"] = "機器人數量",
	},
	bots = {
		en = "Bots",
		de = "KI-Mitspieler",
		es = "Bots",
		fr = "Bots",
		it = "Bot",
		ja = "ボット",
		ko = "봇",
		pl = "Boty",
		["pt-br"] = "Bots",
		ru = "Боты",
		["zh-cn"] = "机器人",
		["zh-tw"] = "機器人",
	},
	none_option = {
		en = "None",
		de = "Keine",
		es = "Ninguno",
		fr = "Aucun",
		it = "Nessuno",
		ja = "なし",
		ko = "없음",
		pl = "Brak",
		["pt-br"] = "Nenhum",
		ru = "Нет",
		["zh-cn"] = "无",
		["zh-tw"] = "無",
	},
	gender_male_abbreviation = {
		en = "(m)",
		de = "(m)",
		es = "(m)",
		fr = "(m)",
		it = "(m)",
		ja = "(男)",
		ko = "(남)",
		pl = "(m)",
		["pt-br"] = "(m)",
		ru = "(м)",
		["zh-cn"] = "(男)",
		["zh-tw"] = "(男)",
	},
	gender_female_abbreviation = {
		en = "(f)",
		de = "(w)",
		es = "(f)",
		fr = "(f)",
		it = "(f)",
		ja = "(女)",
		ko = "(여)",
		pl = "(k)",
		["pt-br"] = "(f)",
		ru = "(ж)",
		["zh-cn"] = "(女)",
		["zh-tw"] = "(女)",
	},
}

local bot_label_prefixes = {
	en = "Bot ",
	de = "KI-Mitspieler ",
	es = "Bot ",
	fr = "Bot ",
	it = "Bot ",
	ja = "ボット ",
	ko = "봇 ",
	pl = "Bot ",
	["pt-br"] = "Bot ",
	ru = "Бот ",
	["zh-cn"] = "机器人 ",
	["zh-tw"] = "機器人 ",
}

for i = 1, table.size(Archetypes) do
	local bot_label = {}
	for language, prefix in pairs(bot_label_prefixes) do
		bot_label[language] = prefix .. i
	end
	localization["character_" .. i] = bot_label
end

return localization
