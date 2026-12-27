class_name OrgNames
extends RefCounted
## 氏族 / 部落命名库：用于组织裂变、联合、新形成时重新取名，避免「·分支」这类机械后缀。
## 只负责提供候选名称与确定性随机抽取；不修改任何模拟状态。

const CLAN_BASES: Array[String] = [
	"苍狼", "白鹤", "赤狐", "青蛇", "黑熊", "金雕", "银鱼", "玉兔", "火凤", "雷豹",
	"风隼", "霜狼", "月鹿", "星熊", "山鹰", "河狸", "石虎", "林猫", "云雀", "海豚",
	"雪豹", "铁牛", "铜驼", "银鹿", "花豹", "竹鼠", "松貂", "藤蛇", "雾鹤", "霞鹜",
	"玄龟", "丹凤", "白泽", "麒麟", "青鸾", "火麟", "冰蚕", "金蟾", "玉蟾", "木灵",
	"水灵", "火灵", "土灵", "风灵", "雷灵", "星灵", "月灵", "日灵", "云灵", "雾灵",
	"雨灵", "雪灵", "霜灵", "露灵", "虹灵", "霞灵", "岚灵", "烟灵", "波灵", "涛灵",
	"潮灵", "汐灵", "溪灵", "泉灵", "潭灵", "湖灵", "江灵", "河灵", "海灵", "山灵",
	"林灵", "谷灵", "原灵", "沙灵", "岩灵", "玉灵", "金灵", "银灵", "铜灵", "铁灵",
]

const TRIBE_BASES: Array[String] = [
	"河谷", "山麓", "青原", "白水", "黑岭", "赤岩", "金沙", "银湖", "翠林", "雾泽",
	"风原", "霜峰", "月湾", "星野", "云岭", "霞谷", "松溪", "竹海", "梅岭", "兰汀",
	"菊坡", "荷塘", "柳岸", "枫林", "杏村", "桃谷", "梨园", "枣林", "桑野", "麻田",
	"稻香", "麦浪", "豆圃", "茶山", "酒泉", "盐池", "铁壁", "铜山", "锡岭", "铅谷",
	"玉峰", "石林", "沙洲", "草海", "花甸", "果岭", "药谷", "菌林", "苔原", "蕨谷",
	"芦苇", "清泉", "碧潭", "飞瀑", "长河", "大湖", "远山", "高岗", "深谷", "平川",
	"朝阳", "落霞", "晚风", "晨雾", "春溪", "夏荫", "秋原", "冬岭", "南坡", "北岸",
]


static func pick_clan_name(used: Dictionary, rng: RandomNumberGenerator) -> String:
	return _pick(CLAN_BASES, "氏族", used, rng)


static func pick_tribe_name(used: Dictionary, rng: RandomNumberGenerator) -> String:
	return _pick(TRIBE_BASES, "部落", used, rng)


static func _pick(bases: Array[String], suffix: String, used: Dictionary, rng: RandomNumberGenerator) -> String:
	var available: Array[String] = []
	for base in bases:
		var candidate := base + suffix
		if not used.has(candidate):
			available.append(candidate)
	if not available.is_empty():
		var idx := 0
		if rng != null:
			idx = rng.randi_range(0, available.size() - 1)
		else:
			idx = absi(hash(available[0])) % available.size()
		return available[idx]
	# 名称库用尽时追加编号，保证不重名
	var serial := 2
	while true:
		for base in bases:
			var candidate2 := "%s%s%d" % [base, suffix, serial]
			if not used.has(candidate2):
				return candidate2
		serial += 1
	return "新" + suffix
