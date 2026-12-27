class_name Agent
extends RefCounted
## 居民 Agent：独立存在于地图上的个体，拥有位置、状态、需求、长期目标与紧急目标。

const STATE_IDLE := "idle"
const STATE_MOVING := "moving"
const STATE_WORKING := "working"
const STATE_GATHERING := "gathering"
const STATE_BUILDING := "building"
const STATE_CARING := "caring"
const STATE_FARMING := "farming"
const STATE_SOCIALIZING := "socializing"
const STATE_EATING := "eating"
const STATE_RESTING := "resting"
const STATE_URGENT := "urgent"
## 幼年/新生儿：不参与成年行为（采集、建造、寻找伴侣等），达到成长年龄后进入普通行为系统
const STATE_DEPENDENT := "dependent"
const STATE_DEAD := "dead"

var id: int = 0
## 居民姓名（姓 + 名；由姓氏与 id/性别确定性生成，不消耗随机流；用于事件播报与界面显示）
var name: String = ""
## 姓氏：初始人口随所属氏族，后代按继嗣规则随父或随母
var surname: String = ""
var family_id: int = 0
var x: int = 0
var y: int = 0
var age: float = 20.0
var health: float = 100.0
var hunger: float = 20.0
var alive: bool = true
## 当前住所（P1 起由住所系统写入）
var house_id: int = -1
## 当前所属聚落（P1 起由聚落系统写入）
var settlement_id: int = -1
## 所属氏族（主归属；由继嗣规则/社会承认决定，不等同于家族或血缘；-1 表示暂无氏族）
var clan_id: int = -1
## 全部氏族成员资格（双系继嗣可同时属于父母双方氏族；主归属为 clan_id）
var clan_ids: Array[int] = []
## 世系群成员资格（B3；主归属 lineage_id，双边继嗣可同时保留双方世系 lineage_ids）
var lineage_id: int = -1
var lineage_ids: Array[int] = []
var carrying_food: float = 0.0
var carrying_wood: float = 0.0
var state: String = STATE_IDLE
## 长期目标：持久保留，直到完成、失效或过期
var long_term_goal: Dictionary = {}
## 紧急目标：由严重需求触发，处理完成后清除并回到长期目标
var urgent_goal: Dictionary = {}
var move_progress: float = 0.0
## 当前格采集进度（0–1）
var gather_progress: float = 0.0
## 当前农田劳动进度（tick）
var farm_progress: float = 0.0
## 出生锚点：定居倾向的参考位置（不是住所）
var anchor_x: int = 0
var anchor_y: int = 0
var death_tick: int = -1
var death_cause: String = ""
## 生物学性别（"female"/"male"），仅用于生殖相关规则判定，不代表社会角色
var sex: String = "female"
## 出生 tick：年龄的权威记录，age 由 (tick - birth_tick) / ticks_per_year 推导
var birth_tick: int = 0
## 预产 tick（-1 表示未妊娠）
var pregnancy_due_tick: int = -1
## 上次分娩 tick（用于生育冷却；初始人口为一个很小的负值）
var last_birth_tick: int = -100000
## 生育能力独立于性别字段：是否可提供配子/遗传贡献、是否可承担妊娠
var gamete_capable: bool = true
var gestation_capable: bool = false


func cell() -> Vector2i:
	return Vector2i(x, y)


func is_child(child_age: float) -> bool:
	return age < child_age


func labor_factor(child_age: float, old_age: float, child_factor: float, old_factor: float) -> float:
	var health_factor := clampf(health / 100.0, 0.1, 1.0)
	var age_factor := 1.0
	if age < child_age:
		age_factor = child_factor
	elif age >= old_age:
		age_factor = old_factor
	return health_factor * age_factor


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"surname": surname,
		"family_id": family_id,
		"x": x,
		"y": y,
		"age": age,
		"health": health,
		"hunger": hunger,
		"alive": alive,
		"house_id": house_id,
		"settlement_id": settlement_id,
		"clan_id": clan_id,
		"clan_ids": clan_ids.duplicate(),
		"lineage_id": lineage_id,
		"lineage_ids": lineage_ids.duplicate(),
		"carrying_food": carrying_food,
		"carrying_wood": carrying_wood,
		"state": state,
		"long_term_goal": _serialize_goal(long_term_goal),
		"urgent_goal": _serialize_goal(urgent_goal),
		"move_progress": move_progress,
		"gather_progress": gather_progress,
		"farm_progress": farm_progress,
		"anchor_x": anchor_x,
		"anchor_y": anchor_y,
		"death_tick": death_tick,
		"death_cause": death_cause,
		"sex": sex,
		"birth_tick": birth_tick,
		"pregnancy_due_tick": pregnancy_due_tick,
		"last_birth_tick": last_birth_tick,
		"gamete_capable": gamete_capable,
		"gestation_capable": gestation_capable,
	}


const _GOAL_INT_KEYS: Array[String] = [
	"path_index", "created_tick", "expires_tick", "arrived_tick", "hold_ticks", "house_id", "dependent_id", "granary_id", "farm_id", "facility_id",
]


static func _serialize_goal(goal: Dictionary) -> Dictionary:
	if goal.is_empty():
		return {}
	var out: Dictionary = goal.duplicate(true)
	var target: Variant = out.get("target", null)
	if target is Vector2i:
		out["target"] = [target.x, target.y]
	var path: Variant = out.get("path", [])
	var serialized: Array = []
	if path is Array:
		for p in path:
			if p is Vector2i:
				serialized.append([p.x, p.y])
	out["path"] = serialized
	for int_key in _GOAL_INT_KEYS:
		if out.has(int_key):
			out[int_key] = int(out[int_key])
	return out


static func _deserialize_goal(raw: Variant) -> Dictionary:
	if not (raw is Dictionary) or (raw as Dictionary).is_empty():
		return {}
	var out: Dictionary = (raw as Dictionary).duplicate(true)
	var path: Variant = out.get("path", [])
	var restored: Array = []
	if path is Array:
		for p in path:
			if p is Array and (p as Array).size() >= 2:
				restored.append(Vector2i(int(p[0]), int(p[1])))
	out["path"] = restored
	if out.has("target") and out["target"] is Array:
		var t: Array = out["target"]
		if t.size() >= 2:
			out["target"] = Vector2i(int(t[0]), int(t[1]))
	for int_key in _GOAL_INT_KEYS:
		if out.has(int_key):
			out[int_key] = int(out[int_key])
	return out


static func from_dict(data: Dictionary) -> Agent:
	var agent := Agent.new()
	agent.id = int(data.get("id", 0))
	agent.name = str(data.get("name", ""))
	agent.surname = str(data.get("surname", ""))
	if agent.surname == "" and agent.name != "":
		agent.surname = agent.name.substr(0, 1)
	agent.family_id = int(data.get("family_id", 0))
	agent.x = int(data.get("x", 0))
	agent.y = int(data.get("y", 0))
	agent.age = float(data.get("age", 20.0))
	agent.health = float(data.get("health", 100.0))
	agent.hunger = float(data.get("hunger", 20.0))
	agent.alive = bool(data.get("alive", true))
	agent.house_id = int(data.get("house_id", -1))
	agent.settlement_id = int(data.get("settlement_id", -1))
	agent.clan_id = int(data.get("clan_id", -1))
	var raw_clans: Variant = data.get("clan_ids", null)
	if raw_clans is Array:
		for cid in (raw_clans as Array):
			if int(cid) >= 0 and not agent.clan_ids.has(int(cid)):
				agent.clan_ids.append(int(cid))
	elif agent.clan_id >= 0:
		agent.clan_ids.append(agent.clan_id)
	agent.lineage_id = int(data.get("lineage_id", -1))
	var raw_lineages: Variant = data.get("lineage_ids", null)
	if raw_lineages is Array:
		for lid in (raw_lineages as Array):
			if int(lid) >= 0 and not agent.lineage_ids.has(int(lid)):
				agent.lineage_ids.append(int(lid))
	elif agent.lineage_id >= 0:
		agent.lineage_ids.append(agent.lineage_id)
	agent.carrying_food = float(data.get("carrying_food", 0.0))
	agent.carrying_wood = float(data.get("carrying_wood", 0.0))
	agent.state = str(data.get("state", STATE_IDLE))
	agent.long_term_goal = _deserialize_goal(data.get("long_term_goal", {}))
	agent.urgent_goal = _deserialize_goal(data.get("urgent_goal", {}))
	agent.move_progress = float(data.get("move_progress", 0.0))
	agent.gather_progress = float(data.get("gather_progress", 0.0))
	agent.farm_progress = float(data.get("farm_progress", 0.0))
	agent.anchor_x = int(data.get("anchor_x", agent.x))
	agent.anchor_y = int(data.get("anchor_y", agent.y))
	agent.death_tick = int(data.get("death_tick", -1))
	agent.death_cause = str(data.get("death_cause", ""))
	agent.sex = str(data.get("sex", "female"))
	agent.birth_tick = int(data.get("birth_tick", 0))
	agent.pregnancy_due_tick = int(data.get("pregnancy_due_tick", -1))
	agent.last_birth_tick = int(data.get("last_birth_tick", -100000))
	agent.gamete_capable = bool(data.get("gamete_capable", true))
	agent.gestation_capable = bool(data.get("gestation_capable", agent.sex == "female"))
	if agent.name == "":
		agent.name = generate_name(agent.id, agent.sex, agent.surname)
	if agent.surname == "":
		agent.surname = agent.name.substr(0, 1)
	return agent


## 姓氏字典（单字姓，供初始氏族与无姓氏居民取姓）
const SURNAMES: Array[String] = [
	"赵", "钱", "孙", "李", "周", "吴", "郑", "王", "冯", "陈", "褚", "卫", "蒋", "沈", "韩", "杨",
	"朱", "秦", "许", "何", "吕", "施", "张", "孔", "曹", "严", "华", "金", "魏", "陶", "姜", "谢",
	"邹", "喻", "柏", "窦", "章", "苏", "潘", "葛", "范", "彭", "鲁", "韦", "马", "苗", "方", "俞",
	"任", "袁", "柳", "鲍", "史", "唐", "费", "薛", "雷", "贺", "汤", "罗", "毕", "郝", "安", "常",
	"于", "傅", "齐", "康", "顾", "孟", "平", "黄", "穆", "萧", "尹", "姚", "邵", "毛", "汪", "宋",
	"庞", "熊", "纪", "舒", "屈", "项", "祝", "董", "梁", "杜", "阮", "蓝", "季", "贾", "江", "童",
	"颜", "郭", "梅", "盛", "林", "钟", "徐", "邱", "高", "夏", "蔡", "田", "樊", "胡", "凌", "霍",
	"莫", "卢", "叶", "白", "程", "温", "晏", "楚", "云", "景", "岑", "简", "容", "连", "游", "商",
]
## 名字字典（双字名，按性别区分）
const FEMALE_GIVEN_NAMES: Array[String] = [
	"婉清", "若曦", "雨桐", "语嫣", "静姝", "灵犀", "清欢", "知夏", "念慈", "思柔",
	"月华", "星阑", "云裳", "采薇", "蒹葭", "桃夭", "灼华", "依依", "霏霏", "皎皎",
	"舒窈", "静好", "如霜", "映雪", "含章", "疏影", "暗香", "凌波", "微澜", "初晴",
	"晚照", "南枝", "北雁", "青黛", "红药", "素心", "锦书", "玉衡", "瑶光", "清歌",
	"半夏", "白露", "霜降", "惊蛰", "谷雨", "小满", "秋分", "冬至", "春晓", "夏荷",
	"秋月", "冬梅", "兰心", "蕙质", "湘君", "洛神", "朝云", "暮雨", "飞燕", "合欢",
	"子衿", "佩玖", "琼琚", "瑶瑟", "玉笙", "锦瑟", "华年", "流萤", "星河", "明霞",
]
const MALE_GIVEN_NAMES: Array[String] = [
	"子轩", "浩然", "明远", "承志", "景行", "文渊", "修远", "思齐", "长风", "云帆",
	"若谷", "怀瑾", "知行", "慕白", "清和", "星河", "岳霖", "松柏", "鸿飞", "泽川",
	"立诚", "安邦", "定远", "伯庸", "仲宣", "叔夜", "季常", "元亮", "景明", "朝阳",
	"星野", "云起", "时安", "知远", "行舟", "望舒", "辰逸", "昭明", "砚秋", "鹤鸣",
	"青松", "白石", "清泉", "高岗", "远山", "长河", "孤鸿", "归舟", "听风", "观澜",
	"守拙", "归真", "致远", "宁静", "澹泊", "明志", "广才", "成学", "韬光", "养晦",
	"凌霄", "逐日", "问天", "昆仑", "沧海", "桑田", "南山", "北海", "东篱", "西窗",
]


static func pick_surname(seed_value: int) -> String:
	return SURNAMES[posmod(seed_value * 17 + 5, SURNAMES.size())]


static func pick_given_name(agent_id: int, sex: String) -> String:
	var pool: Array[String] = FEMALE_GIVEN_NAMES if sex == "female" else MALE_GIVEN_NAMES
	return pool[posmod(agent_id * 13 + 5, pool.size())]


## 由 id、性别与姓氏确定性生成姓名（不消耗随机流，读档后保持一致）。
static func generate_name(agent_id: int, sex: String, surname: String = "") -> String:
	var s := surname if surname != "" else pick_surname(agent_id)
	return s + pick_given_name(agent_id, sex)


## 为居民设置姓氏并同步姓名（名字保持原样，没有名字时按 id/性别生成）。
func assign_surname(new_surname: String) -> void:
	if new_surname == "":
		return
	surname = new_surname
	var given := name
	if given == "":
		given = pick_given_name(id, sex)
	elif name.length() > new_surname.length() and name.begins_with(new_surname):
		return
	elif name.length() > 1:
		given = name.substr(1)
	else:
		given = pick_given_name(id, sex)
	name = surname + given


func display_name() -> String:
	if name != "":
		return name
	name = generate_name(id, sex, surname)
	if surname == "":
		surname = name.substr(0, 1)
	return name
