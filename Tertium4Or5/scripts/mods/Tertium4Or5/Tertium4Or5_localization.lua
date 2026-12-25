local Archetypes = require("scripts/settings/archetype/archetypes")

--- Texts in all 12 game languages.
-- Bot terms follow the game's loc_bot_tag; Tertium, operative and class their in-game terms.
-- The name nods to Vermintide 2's "Ubersreik Five".
local localization = {
	mod_name = {
		en = "Tertium 5... Give or Take",
		de = "Tertium 5... mehr oder weniger",
		es = "Tertium 5... más o menos",
		fr = "Tertium 5... à peu près",
		it = "Tertium 5... più o meno",
		ja = "テルティウム5人組…だいたい",
		ko = "테르티움 5인조... 대충",
		pl = "Tertium 5... mniej więcej",
		["pt-br"] = "Tertium 5... mais ou menos",
		ru = "Терциумская пятёрка... плюс-минус",
		["zh-cn"] = "特提恩五人组…大概",
		["zh-tw"] = "特提恩五人組…大概",
	},
	mod_description = {
		en = "We're the bloody Tertium 5... or 4, or 9, who's counting? Play solo with your own operatives as bots, up to one per class.",
		de = "Wir sind die verdammten Tertium 5... oder 4, oder 9, wer zählt schon mit? Spiele solo mit deinen eigenen Agenten als KI-Mitspielern, bis zu einem pro Klasse.",
		es = "Somos los malditos Tertium 5... o 4, o 9, ¿quién lleva la cuenta? Juega en solitario con tus propios agentes como bots, hasta uno por clase.",
		fr = "On est les foutus Tertium 5... ou 4, ou 9, on ne compte plus ! Jouez en solo avec vos propres agents comme bots, jusqu'à un par classe.",
		it = "Siamo i dannati Tertium 5... o 4, o 9, chi tiene il conto? Gioca in solitario con i tuoi agenti come bot, fino a uno per classe.",
		ja = "俺たちはテルティウム5人組…いや4人組か、9人組か、いちいち数えてられるか！ソロプレイで自分の隊員をボットとして連れていける。クラスごとに1人まで。",
		ko = "우리가 바로 그 망할 테르티움 5인조... 아니 4인조, 9인조, 누가 세고 있겠어? 솔로 플레이에서 내 요원들을 봇으로 데려가세요. 클래스당 최대 1명.",
		pl = "Jesteśmy cholerną Tertium 5... albo 4, albo 9, kto by liczył? Graj solo z własnymi agentami jako botami, maksymalnie jednym na klasę.",
		["pt-br"] = "Somos os malditos Tertium 5... ou 4, ou 9, quem está contando? Jogue sozinho com seus próprios agentes como bots, até um por classe.",
		ru = "Мы — чёртова Терциумская пятёрка... или четвёрка, или девятка, кто считает? Играйте в одиночку со своими оперативниками в роли ботов, до одного на класс.",
		["zh-cn"] = "我们是特提恩贼配军五人组…或者四人组，或者九人组，谁还数啊？单人游戏时让你自己的特工作为机器人加入，每个职业最多一个。",
		["zh-tw"] = "我們是特提恩賊配軍五人組…或者四人組，或者九人組，誰還數啊？單人遊戲時讓你自己的幹員作為機器人加入，每個職業最多一個。",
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
