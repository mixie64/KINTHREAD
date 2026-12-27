class_name AchievementSystem
extends RefCounted
## B8 亲属制度发现成就：只在自然演化且连续稳定满足条件后解锁；玩家干预不会解锁。
## 成就记录跨存档保存；已解锁成就永久保留，不因制度后来消失而撤销。

signal achievement_unlocked(record: Dictionary)

const CATEGORY_LABELS := {
	"descent": "继嗣制度（Descent）",
	"marriage": "婚姻制度（Marriage）",
	"residence": "婚后居住（Post-marital Residence）",
	"care": "照料与抚育（Care & Alloparenting）",
	"alliance": "姻亲与组织联盟（Affinity & Alliance）",
	"composite": "复合制度（Institutional Configurations）",
}

const _LEGACY_DEFINITIONS: Array = [
	{
		"id": "descent_patrilineal", "category": "descent", "title": "父系继嗣", "icon": "△",
		"summary": "氏族开始稳定按照父系确定新生儿的世系与氏族归属。",
		"definition": "父系继嗣是指个体的世系身份主要按照父亲一方的世系关系确定。在采用这一制度的氏族中，新生儿通常继承父亲所属的世系与氏族身份。",
		"mechanics": ["新生儿的主要世系与氏族归属随共同亲本（父亲）一方。", "世系身份通过男性成员向下一代延续。", "这不代表财产、权力或居住安排全部由男性控制。"],
		"hint": "某个氏族可能逐渐转向父系继嗣。",
		"kind": "rule", "fields": {"descent_rule": ["patrilineal"]},
	},
	{
		"id": "descent_matrilineal", "category": "descent", "title": "母系继嗣", "icon": "○",
		"summary": "氏族开始稳定按照母系确定新生儿的世系与氏族归属。",
		"definition": "母系继嗣是指个体的世系身份主要按照母亲一方的世系关系确定。在采用这一制度的氏族中，新生儿将继承母亲所属的世系与氏族身份。",
		"mechanics": ["新生儿的主要世系与氏族归属随妊娠者（母亲）一方。", "世系身份通过女性成员向下一代延续。", "这不意味着所有财产、权力和居住安排都必然由女性控制。"],
		"hint": "某个氏族可能逐渐转向母系继嗣。",
		"kind": "rule", "fields": {"descent_rule": ["matrilineal"]},
	},
	{
		"id": "descent_bilateral", "category": "descent", "title": "双边继嗣", "icon": "◇",
		"summary": "氏族开始稳定采用双系继嗣，同时保留父母双方的世系联系。",
		"definition": "双边继嗣是指个体同时承认父母双方的世系关系，可以同时保留双方世系身份；在模拟中主归属随妊娠者一方，但双方世系成员资格都会被记录。",
		"mechanics": ["新生儿同时登记父母双方的世系成员资格。", "主世系随妊娠者，另一方的世系联系仍然保留。", "双边继嗣使亲属网络同时向父母两边延伸。"],
		"hint": "某个氏族可能逐渐转向双边继嗣。",
		"kind": "rule", "fields": {"descent_rule": ["bilateral"]},
	},
	{
		"id": "descent_ambilineal", "category": "descent", "title": "两可继嗣", "icon": "◈",
		"summary": "氏族开始稳定采用两可继嗣，新生儿归属存活人口较少的父母一方世系。",
		"definition": "两可继嗣是指个体可以在父系或母系之间选择或调整世系归属。在模拟中，新生儿会随存活人口较少的父母一方世系，以平衡不同世系的延续。",
		"mechanics": ["新生儿在父母双方世系之间选择存活人口较少的一方作为主要归属。", "当双方世系人口相同时，主要归属随妊娠者一方。", "两可继嗣有助于小型世系维持人口与延续。"],
		"hint": "某个氏族可能逐渐转向两可继嗣。",
		"kind": "rule", "fields": {"descent_rule": ["ambilineal"]},
	},
	{
		"id": "marriage_clan_exogamy", "category": "marriage", "title": "氏族外婚", "icon": "⚭",
		"summary": "氏族开始稳定要求成员与本氏族之外的人建立婚姻关系。",
		"definition": "氏族外婚是指成员通常需要与本氏族之外的人建立婚姻关系。在模拟中，同氏族成员之间的婚配会被拒绝，婚姻因此成为连接不同氏族的纽带。",
		"mechanics": ["同一氏族的成员不能彼此结为伴侣。", "婚姻关系更容易在不同氏族之间形成。", "近亲禁忌仍然独立生效，外婚不替代近亲排除。"],
		"hint": "某个氏族可能逐渐形成外婚规则。",
		"kind": "rule", "fields": {"marriage_rule": ["clan_exogamy"]},
	},
	{
		"id": "marriage_clan_endogamy", "category": "marriage", "title": "氏族内婚", "icon": "⚭",
		"summary": "氏族开始稳定要求成员在本氏族内部选择婚姻对象。",
		"definition": "氏族内婚是指成员通常需要在本氏族内部选择婚姻对象。在模拟中，与非本氏族成员的婚配会被拒绝，婚姻关系因此更多集中在氏族内部。",
		"mechanics": ["婚配对象需要与自身同属一个氏族。", "跨氏族婚姻会受到规则限制。", "近亲禁忌仍然独立生效，内婚不等于允许近亲婚配。"],
		"hint": "某个氏族可能逐渐形成内婚规则。",
		"kind": "rule", "fields": {"marriage_rule": ["clan_endogamy"]},
	},
	{
		"id": "marriage_polygamy", "category": "marriage", "title": "多配偶制度", "icon": "⚭⚭",
		"summary": "社会开始稳定允许多个伴侣关系并存，并实际参与婚姻形成。",
		"definition": "多配偶制度是指一个居民可以同时拥有多段活跃伴侣关系。模拟通过活跃伴侣上限控制实际行为，群婚、多偶、多妻或多夫都属于这一制度类别。",
		"mechanics": ["居民的活跃伴侣上限大于 1。", "同一居民可以在不同周期继续形成新的伴侣关系。", "具体上限由氏族采用的制度决定。"],
		"hint": "某个氏族可能逐渐放宽伴侣数量限制。",
		"kind": "rule", "fields": {"partnership_system": ["polygamy", "polygyny", "polyandry", "group_marriage"]},
	},
	{
		"id": "residence_virilocal", "category": "residence", "title": "从夫居", "icon": "⌂",
		"summary": "婚姻成立后，配偶迁入丈夫一方的住所，形成从夫居安排。",
		"definition": "从夫居是指婚姻成立后以丈夫一方的原有住所为主要居住地。在模拟中，妻子会迁入丈夫的可用住所；若丈夫住所不可用，则回退到妻子住所或暂维持分居并记录原因。",
		"mechanics": ["婚姻成立后优先让配偶迁入丈夫住所。", "丈夫住所满员或不存在时，会回退到另一方住所。", "迁居不改变氏族归属、家族归属或亲属关系。"],
		"hint": "某个氏族可能逐渐采用从夫居。",
		"kind": "rule", "fields": {"residence_rule": ["virilocal"]},
	},
	{
		"id": "residence_uxorilocal", "category": "residence", "title": "从妻居", "icon": "⌂",
		"summary": "婚姻成立后，配偶迁入妻子一方的住所，形成从妻居安排。",
		"definition": "从妻居是指婚姻成立后以妻子一方的原有住所为主要居住地。在模拟中，丈夫会迁入妻子的可用住所；若妻子住所不可用，则回退到丈夫住所或暂维持分居并记录原因。",
		"mechanics": ["婚姻成立后优先让配偶迁入妻子住所。", "妻子住所满员或不存在时，会回退到另一方住所。", "迁居不改变氏族归属、家族归属或亲属关系。"],
		"hint": "某个氏族可能逐渐采用从妻居。",
		"kind": "rule", "fields": {"residence_rule": ["uxorilocal"]},
	},
	{
		"id": "residence_neolocal", "category": "residence", "title": "新居制", "icon": "⌂",
		"summary": "婚姻成立后，夫妻优先建立或迁入独立于双方原有家庭的新住所。",
		"definition": "新居制是指婚姻成立后夫妻建立新的共同住所，或迁入空闲的独立住所。在模拟中，自动新居制优先使用空闲房屋，没有空闲住房时回退到一方住所或暂维持分居。",
		"mechanics": ["婚姻成立后优先寻找空闲已建成房屋共同迁入。", "没有空闲住房时不会无条件生成住房，而是记录回退原因。", "玩家可以明确指定建立新住所。"],
		"hint": "某个氏族可能逐渐采用新居制。",
		"kind": "rule", "fields": {"residence_rule": ["neolocal"]},
	},
	{
		"id": "residence_ambilocal", "category": "residence", "title": "双居 / 从居", "icon": "⌂⌂",
		"summary": "夫妻婚后维持双方原有住所，或在双方住所之间选择一方居住。",
		"definition": "双居（从双方居）是指夫妻婚后各自保留原有住所，不立即合并为同一住所；如果只有一方有可用住所，则迁入该方住所。",
		"mechanics": ["双方都有住所时各自保留住所，不重复计算人口。", "只有一方有住所时，另一方迁入该住所。", "双方都没有住所时暂维持分居并记录原因。"],
		"hint": "某个氏族可能逐渐采用双居或从居规则。",
		"kind": "rule", "fields": {"residence_rule": ["ambilocal"]},
	},
	{
		"id": "care_multi_caregiver", "category": "care", "title": "多人共同照料", "icon": "♡",
		"summary": "社会自然形成了多名照料者共同照顾同一名儿童的稳定安排。",
		"definition": "多人共同照料是指一名幼年成员同时拥有两名或以上活跃照料者。照料者可能来自同一家庭，也可能来自不同家庭、世系或氏族。",
		"mechanics": ["同一名幼年成员同时拥有至少两条活跃照料关系。", "照料关系记录在谱系中，不会因迁居或婚姻自动删除。", "照料者可以为生物父母、社会父母或其他亲属。"],
		"hint": "当多名居民共同承担同一名儿童的照料时可能发现。",
		"kind": "care_multi",
	},
	{
		"id": "care_cross_clan", "category": "care", "title": "跨氏族照料", "icon": "♡",
		"summary": "照料关系跨越了氏族边界，不同氏族的成员共同承担儿童照料。",
		"definition": "跨氏族照料是指照料者与被照料者分属不同氏族的稳定照料安排。它使照料关系成为连接不同亲属群体的纽带。",
		"mechanics": ["活跃照料关系的照料者与被照料者属于不同氏族。", "照料关系可以跨越家庭、世系与氏族边界。", "被照料者的氏族归属不会因照料关系而改变。"],
		"hint": "当不同氏族的成员承担同一名儿童的照料时可能发现。",
		"kind": "care_cross_clan",
	},
	{
		"id": "care_non_bio", "category": "care", "title": "非生物亲属照料", "icon": "♡",
		"summary": "非生物父母稳定承担了儿童的日常照料，形成社会性照料安排。",
		"definition": "非生物亲属照料是指照料者不是被照料者的生物学父母，但仍稳定承担照料责任，例如收养父母、继亲或其他亲属。",
		"mechanics": ["照料者不在被照料者的生物父母名单中。", "社会亲子关系与生物亲子关系分开记录。", "照料关系不改变儿童与生物父母的血缘事实。"],
		"hint": "当非生物父母承担稳定照料时可能发现。",
		"kind": "care_non_bio",
	},
	{
		"id": "marriage_alliance", "category": "alliance", "title": "氏族婚姻联盟", "icon": "⚭",
		"summary": "两个氏族之间通过持续的婚姻关系形成了稳定的联盟联系。",
		"definition": "氏族婚姻联盟是指两个氏族之间自然形成了多段婚姻关系，婚姻成为维系两个群体持续联系的重要方式。",
		"mechanics": ["两个氏族之间自然形成至少两段婚姻关系。", "婚姻可以成为不同群体之间联盟与交换的纽带。", "统计只计入自然形成的婚姻，不计入玩家强制安排的婚姻。"],
		"hint": "当两个氏族之间持续出现自然婚姻时可能发现。",
		"kind": "marriage_alliance",
	},
	{
		"id": "cross_tribe_marriage", "category": "alliance", "title": "跨部落联姻", "icon": "⚭",
		"summary": "不同部落的氏族之间自然建立了婚姻联系。",
		"definition": "跨部落联姻是指分属不同部落的氏族成员之间自然形成婚姻关系，使婚姻网络跨越了更高一级的组织边界。",
		"mechanics": ["自然形成的婚姻双方分属不同部落。", "婚姻联系可以促进部落之间的接触与联盟。", "统计只计入自然形成的婚姻。"],
		"hint": "当不同部落的成员自然结为伴侣时可能发现。",
		"kind": "cross_tribe_marriage",
	},
	{
		"id": "composite_matrilineal_uxorilocal", "category": "composite", "title": "母系继嗣与从妻居", "icon": "◇⌂",
		"summary": "同一氏族同时稳定采用母系继嗣与从妻居，形成母系—从妻居组合。",
		"definition": "母系继嗣与从妻居组合是指氏族同时按照母系确定世系归属，并在婚姻后以妻子住所为主要居住地。两者共同强化了女性一方的世系与居住联系。",
		"mechanics": ["新生儿的主要世系与氏族归属随母亲一方。", "婚姻成立后丈夫迁入妻子住所。", "这是制度组合，不改变其他亲属关系事实。"],
		"hint": "某个氏族可能同时演化出母系继嗣与从妻居。",
		"kind": "rule", "fields": {"descent_rule": ["matrilineal"], "residence_rule": ["uxorilocal"]},
	},
	{
		"id": "composite_patrilineal_virilocal", "category": "composite", "title": "父系继嗣与从夫居", "icon": "△⌂",
		"summary": "同一氏族同时稳定采用父系继嗣与从夫居，形成父系—从夫居组合。",
		"definition": "父系继嗣与从夫居组合是指氏族同时按照父系确定世系归属，并在婚姻后以丈夫住所为主要居住地。两者共同强化了男性一方的世系与居住联系。",
		"mechanics": ["新生儿的主要世系与氏族归属随父亲一方。", "婚姻成立后妻子迁入丈夫住所。", "这是制度组合，不改变其他亲属关系事实。"],
		"hint": "某个氏族可能同时演化出父系继嗣与从夫居。",
		"kind": "rule", "fields": {"descent_rule": ["patrilineal"], "residence_rule": ["virilocal"]},
	},
]

## 正式成就目录：采用标准人类学概念（继嗣、婚配、婚后居住、合作抚育、姻亲联盟等）命名与阐释。
const DEFINITIONS: Array = [
	{
		"id": "descent_patrilineal", "category": "descent", "title": "父系继嗣（Patrilineal Descent）", "academic_term": "Patrilineal descent / Agnation", "icon": "△",
		"summary": "氏族开始稳定按父系世系确定新生儿的继嗣群成员资格。",
		"definition": "父系继嗣（patrilineal descent）是指个体通过男性世系链条追溯祖源，并依此获得继嗣群（descent group）成员资格。在单系继嗣体系中，子女随父亲所属世系与氏族。",
		"mechanics": ["新生儿的氏族归属优先随共同亲本（父方）。", "若父方没有有效氏族，则回退到妊娠者（母方）一方。", "世系身份通过男性成员的关系向下一代延续。"],
		"theory_note": "继嗣规则只规定成员资格与世系归属，不等同于财产继承、婚后居住或政治权力。现实中父系继嗣常与从夫居并存，但继嗣、居住与继承在分析上应分开。",
		"hint": "某个氏族可能逐渐形成按父系传递世系身份的规则。",
		"kind": "rule", "fields": {"descent_rule": ["patrilineal"]},
	},
	{
		"id": "descent_matrilineal", "category": "descent", "title": "母系继嗣（Matrilineal Descent）", "academic_term": "Matrilineal descent", "icon": "○",
		"summary": "氏族开始稳定按母系世系确定新生儿的继嗣群成员资格。",
		"definition": "母系继嗣（matrilineal descent）是指个体通过女性世系链条追溯祖源，并依此获得继嗣群成员资格。在母系继嗣体系中，子女继承母亲所属的世系与氏族身份。",
		"mechanics": ["新生儿的氏族归属优先随妊娠者（母方）。", "若母方没有有效氏族，则回退到共同亲本（父方）一方。", "世系身份通过女性成员的关系向下一代延续。"],
		"theory_note": "母系继嗣不等于母权制（matriarchy）。世系身份可以经女性传递，而居住安排、财产继承与政治权威仍可能由男性亲属（如舅父）掌握；模拟只实现成员资格规则。",
		"hint": "某个氏族可能逐渐形成按母系传递世系身份的规则。",
		"kind": "rule", "fields": {"descent_rule": ["matrilineal"]},
	},
	{
		"id": "descent_bilateral", "category": "descent", "title": "双系继嗣（Bilateral Descent）", "academic_term": "Bilateral / Cognatic descent", "icon": "◇",
		"summary": "氏族开始稳定采用双系继嗣，同时承认父母双方的世系联系。",
		"definition": "双系继嗣（bilateral descent）是指个体同时承认父母双方的世系关系，可以同时获得双方继嗣群的成员资格；亲属网络因此同时向父母两边延伸。",
		"mechanics": ["新生儿同时登记父母双方的世系成员资格。", "主要氏族归属随妊娠者一方，另一方的世系联系仍然保留。", "双系继嗣使个体嵌入父母双方的亲属网络。"],
		"theory_note": "双系继嗣并不要求存在固定的单系继嗣群；在人类学中，双系（bilateral/cognatic）强调通过父母双方追溯亲属关系，与单系继嗣（unilineal descent）形成对照。",
		"hint": "某个氏族可能逐渐采用同时承认父母双方世系的双系规则。",
		"kind": "rule", "fields": {"descent_rule": ["bilateral"]},
	},
	{
		"id": "descent_ambilineal", "category": "descent", "title": "两可继嗣（Ambilineal Descent）", "academic_term": "Ambilineal descent", "icon": "◈",
		"summary": "氏族开始稳定采用两可继嗣，在父母双方世系之间选择成员归属。",
		"definition": "两可继嗣（ambilineal descent）是指个体可以在父系或母系之间选择、调整或依情境决定自己的世系归属，而不是固定只随一方。",
		"mechanics": ["新生儿在父母双方世系之间选择存活人口较少的一方作为主要归属。", "当双方世系人口相同时，主要归属随妊娠者一方。", "两可继嗣有助于小型世系维持人口与延续。"],
		"theory_note": "两可继嗣常见于世系规模需要维持、人口稀疏或资源与居住选择较灵活的社会。模拟以存活人口较少一方作为简化选择标准，现实中还可能有财产、居住、个人选择等标准。",
		"hint": "某个氏族可能逐渐形成可在父母双方世系间选择的继嗣规则。",
		"kind": "rule", "fields": {"descent_rule": ["ambilineal"]},
	},
	{
		"id": "marriage_clan_exogamy", "category": "marriage", "title": "氏族外婚（Clan Exogamy）", "academic_term": "Clan exogamy", "icon": "⚭",
		"summary": "氏族开始稳定要求成员与本氏族之外的人建立婚姻关系。",
		"definition": "氏族外婚（clan exogamy）是指禁止或限制同一继嗣群（氏族）内部成员之间的婚配，婚姻对象必须来自其他群体。外婚规则通常被视为亲属联盟与群体间交换的重要机制。",
		"mechanics": ["同一氏族的成员不能彼此结为伴侣。", "婚姻关系更容易在不同氏族之间形成。", "近亲禁忌独立生效，外婚规则不替代近亲排除。"],
		"theory_note": "外婚（exogamy）常与乱伦禁忌（incest taboo）和联盟理论（alliance theory）联系在一起，但外婚的范围因社会而异。氏族外婚不等于禁止所有亲属婚配；模拟中近亲禁忌由独立规则处理。",
		"hint": "某个氏族可能逐渐形成禁止同氏族通婚的外婚规则。",
		"kind": "rule", "fields": {"marriage_rule": ["clan_exogamy"]},
	},
	{
		"id": "marriage_clan_endogamy", "category": "marriage", "title": "氏族内婚（Clan Endogamy）", "academic_term": "Clan endogamy", "icon": "⚭",
		"summary": "氏族开始稳定要求成员在本氏族内部选择婚姻对象。",
		"definition": "氏族内婚（clan endogamy）是指成员通常需要在本氏族或本群体内部选择婚姻对象，跨群体婚配受到限制。内婚常与群体边界维护、财产集中和身份延续相关。",
		"mechanics": ["婚配对象需要与自身同属一个氏族。", "跨氏族婚姻会受到规则限制。", "近亲禁忌仍然独立生效，内婚不等于允许近亲婚配。"],
		"theory_note": "内婚（endogamy）与外婚（exogamy）是婚姻规则的两个方向，可以在不同社会层级上并存（如部落内婚、氏族外婚）。内婚规则维护群体边界，但并不取消近亲禁忌。",
		"hint": "某个氏族可能逐渐形成优先或限定在本氏族内部通婚的规则。",
		"kind": "rule", "fields": {"marriage_rule": ["clan_endogamy"]},
	},
	{
		"id": "marriage_polygamy", "category": "marriage", "title": "多偶制（Polygamy / Plural Marriage）", "academic_term": "Polygamy / Polygyny / Polyandry", "icon": "⚭⚭",
		"summary": "社会开始稳定允许多个伴侣关系并存，并实际参与婚姻形成。",
		"definition": "多偶制（polygamy）是指一个个体可以同时拥有多段婚姻或伴侣关系。人类学通常区分多妻制（polygyny）、多夫制（polyandry）以及群婚（group marriage）等形态。",
		"mechanics": ["居民的活跃伴侣上限大于 1。", "同一居民可以在不同周期继续形成新的伴侣关系。", "具体上限由氏族采用的制度决定，并实际影响伴侣形成。"],
		"theory_note": "群婚（group marriage）在人类学文献中含义存在争议，常指两性群体之间的关系，而不能简单等同于“多伴侣”。模拟以多活跃伴侣上限近似多偶安排，应在解读时区分多妻、多夫与群婚概念。",
		"hint": "某个氏族可能逐渐放宽伴侣数量限制，形成多偶安排。",
		"kind": "rule", "fields": {"partnership_system": ["polygamy", "polygyny", "polyandry", "group_marriage"]},
	},
	{
		"id": "residence_virilocal", "category": "residence", "title": "从夫居（Virilocality）", "academic_term": "Virilocality / Patrilocality", "icon": "⌂",
		"summary": "婚姻成立后配偶迁入丈夫一方住所，形成从夫居安排。",
		"definition": "从夫居（virilocality，亦常称 patrilocality）是指婚后夫妻以丈夫一方的原有住所或社区为主要居住地，妻子迁入丈夫住所。",
		"mechanics": ["婚姻成立后优先让配偶迁入丈夫住所。", "丈夫住所满员或不存在时，回退到妻子住所或暂维持分居并记录原因。", "迁居不改变氏族归属、世系归属或亲子关系。"],
		"theory_note": "从夫居常与父系继嗣并存，但二者并非逻辑必然绑定。婚后居住（post-marital residence）是独立的制度维度，影响家户组成与地方群体，却不自动改变继嗣规则。",
		"hint": "某个氏族可能逐渐形成婚后以丈夫住所为主的居住规则。",
		"kind": "rule", "fields": {"residence_rule": ["virilocal"]},
	},
	{
		"id": "residence_uxorilocal", "category": "residence", "title": "从妻居（Uxorilocality）", "academic_term": "Uxorilocality / Matrilocality", "icon": "⌂",
		"summary": "婚姻成立后配偶迁入妻子一方住所，形成从妻居安排。",
		"definition": "从妻居（uxorilocality，亦常称 matrilocality）是指婚后夫妻以妻子一方的原有住所或社区为主要居住地，丈夫迁入妻子住所。",
		"mechanics": ["婚姻成立后优先让配偶迁入妻子住所。", "妻子住所满员或不存在时，回退到丈夫住所或暂维持分居并记录原因。", "迁居不改变氏族归属、世系归属或亲子关系。"],
		"theory_note": "从妻居常与母系继嗣、母系家户联系在一起，但母系社会也可能采用从舅居（avunculocal）等其他居住安排。模拟中从妻居与继嗣规则分别独立配置。",
		"hint": "某个氏族可能逐渐形成婚后以妻子住所为主的居住规则。",
		"kind": "rule", "fields": {"residence_rule": ["uxorilocal"]},
	},
	{
		"id": "residence_neolocal", "category": "residence", "title": "新居制（Neolocality）", "academic_term": "Neolocality", "icon": "⌂",
		"summary": "婚姻成立后夫妻优先建立或迁入独立于双方原有家庭的新住所。",
		"definition": "新居制（neolocality）是指婚后夫妻不迁入任何一方原有住所，而是建立新的共同住所或迁入独立住房，形成以夫妻为核心的新家户。",
		"mechanics": ["婚姻成立后优先寻找空闲已建成房屋共同迁入。", "没有空闲住房时不会无条件生成住房，而是回退到一方住所或暂维持分居并记录原因。", "玩家可以明确指定建立新住所。"],
		"theory_note": "新居制常与核心家庭（nuclear family）、双系亲属网络以及市场化住房供给相关。模拟中住房受既有房屋系统约束，新居制不会凭空生成无限住房。",
		"hint": "某个氏族可能逐渐形成婚后另建或迁入独立新住所的规则。",
		"kind": "rule", "fields": {"residence_rule": ["neolocal"]},
	},
	{
		"id": "residence_ambilocal", "category": "residence", "title": "双居 / 两可居（Ambilocality）", "academic_term": "Ambilocality", "icon": "⌂⌂",
		"summary": "夫妻婚后维持双方原有住所，或在双方住所之间选择一方居住。",
		"definition": "两可居（ambilocality）是指婚后夫妻可以在双方原有住所之间选择，或同时保持与双方住所的联系；它强调居住选择的灵活性，而非固定从一方。",
		"mechanics": ["双方都有住所时各自保留住所，不重复计算人口。", "只有一方有住所时，另一方迁入该住所。", "双方都没有住所时暂维持分居并记录原因。"],
		"theory_note": "两可居（ambilocality）与双居（duolocality）在人类学中常被用来描述婚后居住的灵活安排，应与普通分居（separate residence）区分；模拟以保留双方住所关联来表示双居。",
		"hint": "某个氏族可能逐渐形成婚后可保留双方住所或灵活选择一方居住的规则。",
		"kind": "rule", "fields": {"residence_rule": ["ambilocal"]},
	},
	{
		"id": "care_multi_caregiver", "category": "care", "title": "合作抚育（Cooperative Breeding）", "academic_term": "Cooperative breeding / Alloparenting", "icon": "♡",
		"summary": "社会自然形成了多名照料者共同照顾同一名儿童的稳定安排。",
		"definition": "合作抚育（cooperative breeding）与异亲照料（alloparenting）是指除生物父母之外，其他个体共同承担幼年成员照料责任的社会安排，是人类社会的重要特征之一。",
		"mechanics": ["同一名幼年成员同时拥有至少两条活跃照料关系。", "照料关系记录在谱系中，不会因迁居或婚姻自动删除。", "照料者可以为生物父母、社会父母或其他亲属。"],
		"theory_note": "合作抚育常与祖母假说（grandmother hypothesis）、亲属支持网络和集体育儿研究相关。模拟只统计活跃照料关系数量，不评估照料质量或适应度收益。",
		"hint": "当多名居民共同承担同一名儿童的日常照料时可能发现。",
		"kind": "care_multi",
	},
	{
		"id": "care_cross_clan", "category": "care", "title": "跨氏族异亲照料（Cross-clan Alloparenting）", "academic_term": "Cross-clan alloparenting", "icon": "♡",
		"summary": "照料关系跨越了氏族边界，不同氏族的成员共同承担儿童照料。",
		"definition": "跨氏族异亲照料是指照料者与被照料者分属不同继嗣群（氏族）的稳定照料安排。它使照料关系成为连接不同亲属群体的社会纽带。",
		"mechanics": ["活跃照料关系的照料者与被照料者属于不同氏族。", "照料关系可以跨越家庭、世系与氏族边界。", "被照料者的氏族归属不会因照料关系而改变。"],
		"theory_note": "照料关系并不总是局限于继嗣群内部；跨群体照料可以补充婚姻联盟，形成额外的社会联结，但不会自动改变亲子或继嗣事实。",
		"hint": "当不同氏族的成员承担同一名儿童的照料时可能发现。",
		"kind": "care_cross_clan",
	},
	{
		"id": "care_non_bio", "category": "care", "title": "社会亲子照料（Social Parenthood）", "academic_term": "Social parenthood / Fosterage", "icon": "♡",
		"summary": "非生物父母稳定承担了儿童的日常照料，形成社会性亲子照料安排。",
		"definition": "社会亲子照料是指照料者不是被照料者的生物学父母，但仍稳定承担照料责任。它涵盖收养、寄养（fosterage）、继亲照料及其他社会亲属安排。",
		"mechanics": ["照料者不在被照料者的生物父母名单中。", "社会亲子关系与生物亲子关系分开记录。", "照料关系不改变儿童与生物父母的血缘事实。"],
		"theory_note": "社会亲子关系（social parenthood）与生物亲子关系（biological parenthood）应明确区分。不同社会对收养、寄养与继亲的权利义务安排差异很大，模拟只记录照料事实。",
		"hint": "当非生物父母承担稳定照料时可能发现。",
		"kind": "care_non_bio",
	},
	{
		"id": "care_grandparent", "category": "care", "title": "祖辈照料（Grandparental Alloparenting）", "academic_term": "Grandparental care / Alloparenting", "icon": "♡",
		"summary": "祖辈稳定承担了孙辈的照料责任，形成隔代异亲照料安排。",
		"definition": "祖辈照料是指祖父母或外祖父母对孙辈承担日常照料责任。在人类学与演化人类学中，祖辈照料被视为合作抚育和异亲照料的重要形式。",
		"mechanics": ["活跃照料关系中的照料者是被照料者的生物祖辈。", "祖辈关系通过谱系中的生物亲子链识别。", "照料关系不改变儿童与父母的生物亲子事实。"],
		"theory_note": "祖母假说（grandmother hypothesis）强调祖辈在人类延长寿命与合作抚育中的可能作用。模拟仅识别谱系上的祖孙照料关系，不推断其演化功能或健康效应。",
		"hint": "当祖辈稳定照料孙辈时可能发现。",
		"kind": "care_grandparent",
	},
	{
		"id": "adoption_established", "category": "care", "title": "收养关系（Adoption）", "academic_term": "Adoption", "icon": "♡",
		"summary": "社会中自然形成了稳定的收养关系，非生物父母成为儿童的社会父母。",
		"definition": "收养（adoption）是指通过社会制度或实践，将非生物子女纳入抚养关系并建立社会亲子身份的安排。收养是亲属关系建构的重要方式之一。",
		"mechanics": ["谱系中存在收养类型的社会亲子边。", "收养父母与儿童没有生物亲子边，但承担社会父母身份。", "收养不删除或改写儿童与生物父母的亲子事实。"],
		"theory_note": "人类学中的收养（adoption）与寄养（fosterage）形式多样，如过继、命名收养、临时寄养等。模拟将收养记录为社会亲子边，与生物亲子边分开保存。",
		"hint": "当收养关系稳定形成时可能发现。",
		"kind": "adoption_parent",
	},
	{
		"id": "step_parent_established", "category": "care", "title": "继亲关系（Step-parenting）", "academic_term": "Step-parenting / Blended family", "icon": "♡",
		"summary": "因再婚或伴侣关系形成了稳定的继亲照料关系。",
		"definition": "继亲关系（step-parenting）是指因父母再婚或建立新伴侣关系而形成的非生物亲子关系。继亲家庭是亲属关系重组的重要形式。",
		"mechanics": ["谱系中存在继亲类型的社会亲子边。", "继亲关系不改变儿童与生物父母的亲子事实。", "继亲与收养在模拟中属于不同类型的社会亲子关系。"],
		"theory_note": "继亲关系常与再婚、家庭重组（blended family）相关。继亲不等同于收养，也不自动获得与生物父母相同的权利义务；模拟只记录关系类型，不设定继承或权威规则。",
		"hint": "当再婚或新伴侣关系形成稳定继亲照料时可能发现。",
		"kind": "step_parent",
	},
	{
		"id": "marriage_alliance", "category": "alliance", "title": "姻亲联盟（Affinal Alliance）", "academic_term": "Affinal alliance", "icon": "⚭",
		"summary": "两个氏族之间通过持续的婚姻关系形成了稳定的姻亲联盟。",
		"definition": "姻亲联盟（affinal alliance）是指两个亲属群体之间通过反复婚姻交换形成的持续联系。联盟理论（alliance theory）将婚姻视为群体之间建立联盟与社会交换的重要机制。",
		"mechanics": ["两个氏族之间自然形成至少两段婚姻关系。", "婚姻可以成为不同群体之间联盟与交换的纽带。", "统计只计入自然形成的婚姻，不计入玩家强制安排的婚姻。"],
		"theory_note": "婚姻联盟不等同于正式政治同盟或条约关系。模拟以两氏族之间的婚姻数量衡量姻亲联系强度，不推断聘礼、嫁妆或政治等级。",
		"hint": "当两个氏族之间持续出现自然婚姻时可能发现。",
		"kind": "marriage_alliance",
	},
	{
		"id": "cross_tribe_marriage", "category": "alliance", "title": "跨部落联姻（Inter-tribal Marriage）", "academic_term": "Inter-tribal marriage", "icon": "⚭",
		"summary": "不同部落的氏族之间自然建立了婚姻联系。",
		"definition": "跨部落联姻是指分属不同部落的氏族成员之间形成婚姻关系，使婚姻网络跨越了更高一级的组织边界，可能促进更大范围的亲属与政治联系。",
		"mechanics": ["自然形成的婚姻双方分属不同部落。", "婚姻联系可以促进部落之间的接触与联盟。", "统计只计入自然形成的婚姻。"],
		"theory_note": "跨部落婚姻可以扩展亲属网络与联盟范围，但婚姻联系不必然导致部落合并或政治整合；模拟中联姻与部落形成是分别评估的过程。",
		"hint": "当不同部落的成员自然结为伴侣时可能发现。",
		"kind": "cross_tribe_marriage",
	},
	{
		"id": "tribal_endogamy_practice", "category": "alliance", "title": "部落内婚实践（Tribal Endogamy in Practice）", "academic_term": "Tribal endogamy / Clan exogamy", "icon": "⚭",
		"summary": "实际婚姻多发生在同一部落内部的不同氏族之间，形成部落内婚与氏族外婚并存的格局。",
		"definition": "部落内婚（tribal endogamy）是指婚姻对象主要来自同一部落内部；当它与氏族外婚（clan exogamy）并存时，形成“部落内婚、氏族外婚”的双层婚配结构。",
		"mechanics": ["自然形成的婚姻双方分属同一活跃部落下的不同氏族。", "统计的是实际婚姻分布，不是模拟中正式规定的部落婚配规则。", "达到稳定的自然婚姻数量后解锁。"],
		"theory_note": "部落内婚与氏族外婚可以在不同层级上并存，是亲属组织研究中的经典结构（如两合组织、联姻群体）。模拟没有部落层级的婚配禁令，因此这里记录的是实际行为模式而非成文规则。",
		"hint": "当同一部落内部不同氏族之间持续出现自然婚姻时可能发现。",
		"kind": "tribal_endogamy",
	},
	{
		"id": "composite_matrilineal_uxorilocal", "category": "composite", "title": "母系继嗣与从妻居（Matrilineal Descent + Uxorilocality）", "academic_term": "Matrilineal-uxorilocal complex", "icon": "◇⌂",
		"summary": "同一氏族同时稳定采用母系继嗣与从妻居，形成母系—从妻居制度组合。",
		"definition": "母系继嗣与从妻居组合是指氏族同时按照母系确定世系归属，并在婚姻后以妻子住所为主要居住地。两者共同强化了女性一方的世系与居住联系。",
		"mechanics": ["新生儿的主要世系与氏族归属随母亲一方。", "婚姻成立后丈夫迁入妻子住所。", "这是制度组合，不改变其他亲属关系事实。"],
		"theory_note": "母系继嗣与从妻居常共同出现，但并非逻辑必然；母系社会也可能采用从舅居（avunculocal）等安排。分析时应把继嗣、居住与继承分开。",
		"hint": "某个氏族可能同时演化出母系继嗣与从妻居。",
		"kind": "rule", "fields": {"descent_rule": ["matrilineal"], "residence_rule": ["uxorilocal"]},
	},
	{
		"id": "composite_patrilineal_virilocal", "category": "composite", "title": "父系继嗣与从夫居（Patrilineal Descent + Virilocality）", "academic_term": "Patrilineal-virilocal complex", "icon": "△⌂",
		"summary": "同一氏族同时稳定采用父系继嗣与从夫居，形成父系—从夫居制度组合。",
		"definition": "父系继嗣与从夫居组合是指氏族同时按照父系确定世系归属，并在婚姻后以丈夫住所为主要居住地。两者共同强化了男性一方的世系与居住联系。",
		"mechanics": ["新生儿的主要世系与氏族归属随父亲一方。", "婚姻成立后妻子迁入丈夫住所。", "这是制度组合，不改变其他亲属关系事实。"],
		"theory_note": "父系继嗣与从夫居常并称为父系—从夫居体系（patrilineal-virilocal complex），但继嗣、居住与财产继承仍是可分别分析的制度维度。",
		"hint": "某个氏族可能同时演化出父系继嗣与从夫居。",
		"kind": "rule", "fields": {"descent_rule": ["patrilineal"], "residence_rule": ["virilocal"]},
	},
]

var unlocked: Dictionary = {}  # achievement_id -> record
var _pending: Array = []
var _candidates: Dictionary = {}
var _processed_event_index: int = 0
var _natural_rules: Dictionary = {}  # clan_id -> {field: {value, tick, event_id}}
var _natural_partnerships: Dictionary = {}  # key -> info
var _last_natural_partnership_event_id: int = -1

var _agents: Array
var _genealogy: Genealogy
var _society: SocietySystem
var _organization: OrganizationSystem
var _care: CareSystem
var _history: WorldHistory
var _stats: Dictionary
var _cfg: Dictionary


func setup(agents: Array, genealogy: Genealogy, society: SocietySystem, organization: OrganizationSystem, care: CareSystem, history: WorldHistory, stats: Dictionary, cfg: Dictionary) -> void:
	_agents = agents
	_genealogy = genealogy
	_society = society
	_organization = organization
	_care = care
	_history = history
	_stats = stats
	_cfg = cfg if cfg is Dictionary else {}


var _agent_lookup: Dictionary = {}


func bind_agent_lookup(lookup: Dictionary) -> void:
	_agent_lookup = lookup


func _agent_by_id(agent_id: int) -> Agent:
	if not _agent_lookup.is_empty():
		return _agent_lookup.get(agent_id, null)
	for a_v in _agents:
		var a: Agent = a_v
		if a.id == agent_id:
			return a
	return null


func _definitions_by_id() -> Dictionary:
	var out: Dictionary = {}
	for d_v in DEFINITIONS:
		out[str((d_v as Dictionary)["id"])] = d_v
	return out


func definition_of(achievement_id: String) -> Dictionary:
	for d_v in DEFINITIONS:
		var d: Dictionary = d_v
		if str(d["id"]) == achievement_id:
			return d
	return {}


func total_count() -> int:
	return DEFINITIONS.size()


func unlocked_count() -> int:
	return unlocked.size()


func is_unlocked(achievement_id: String) -> bool:
	return unlocked.has(achievement_id)


func record_of(achievement_id: String) -> Dictionary:
	return unlocked.get(achievement_id, {})


func take_pending_notifications() -> Array:
	var out := _pending.duplicate()
	_pending.clear()
	return out


func clear_pending_notifications() -> void:
	_pending.clear()


func to_dict() -> Dictionary:
	return {
		"unlocked": unlocked.duplicate(true),
		"candidates": _candidates.duplicate(true),
	}


func from_dict(data: Dictionary) -> void:
	unlocked.clear()
	_candidates.clear()
	_pending.clear()
	_processed_event_index = 0
	_natural_rules.clear()
	_natural_partnerships.clear()
	_last_natural_partnership_event_id = -1
	if not (data is Dictionary):
		return
	var cand_raw: Variant = data.get("candidates", {})
	if cand_raw is Dictionary:
		for ckey in (cand_raw as Dictionary).keys():
			var cval: Variant = (cand_raw as Dictionary)[ckey]
			if cval is Dictionary:
				var cdict: Dictionary = _normalize_value((cval as Dictionary).duplicate(true))
				cdict["count"] = int(cdict.get("count", 0))
				cdict["first_tick"] = int(cdict.get("first_tick", 0))
				_candidates[str(ckey)] = cdict
	var raw: Variant = data.get("unlocked", {})
	if not (raw is Dictionary):
		return
	for key in (raw as Dictionary).keys():
		var rec_v: Variant = (raw as Dictionary)[key]
		if not (rec_v is Dictionary):
			continue
		var rec: Dictionary = _normalize_value((rec_v as Dictionary).duplicate(true))
		var aid := str(rec.get("achievement_id", key))
		rec["achievement_id"] = aid
		rec["unlock_tick"] = int(rec.get("unlock_tick", 0))
		rec["unlock_year"] = int(rec.get("unlock_year", 0))
		rec["organization_id"] = int(rec.get("organization_id", -1))
		rec["discovery_event_id"] = int(rec.get("discovery_event_id", -1))
		unlocked[aid] = rec


## JSON 往返会把整数变成浮点；递归还原整数值，保证存档前后成就记录逐字段一致。
func _normalize_value(value: Variant) -> Variant:
	if value is Dictionary:
		var out: Dictionary = {}
		for key in (value as Dictionary).keys():
			out[key] = _normalize_value((value as Dictionary)[key])
		return out
	if value is Array:
		var arr: Array = []
		for item in (value as Array):
			arr.append(_normalize_value(item))
		return arr
	if typeof(value) == TYPE_FLOAT:
		var f := float(value)
		if is_equal_approx(f, round(f)):
			return int(round(f))
	return value


## 读档后从 WorldHistory 重建自然演化来源与自然婚姻集合（不改变已解锁成就）。
func rebuild_from_history(history: WorldHistory) -> void:
	_history = history
	_processed_event_index = 0
	_natural_rules.clear()
	_natural_partnerships.clear()
	_last_natural_partnership_event_id = -1
	_process_new_events()


func _process_new_events() -> void:
	if _history == null:
		return
	var events: Array = _history.events
	while _processed_event_index < events.size():
		var ev: Dictionary = events[_processed_event_index]
		_processed_event_index += 1
		_ingest_event(ev)


func _ensure_natural(clan_id: int) -> Dictionary:
	if not _natural_rules.has(clan_id):
		_natural_rules[clan_id] = {}
	return _natural_rules[clan_id]


func _set_natural_fields(clan_id: int, fields: Dictionary, tick: int, event_id: int) -> void:
	if fields.is_empty():
		return
	var rec := _ensure_natural(clan_id)
	for key in fields.keys():
		rec[str(key)] = {"value": str(fields[key]), "tick": tick, "event_id": event_id}


func _fields_from_institution(inst_id: String) -> Dictionary:
	if _society == null or not _society.institutions.has(inst_id):
		return {}
	var inst: KinshipInstitution = _society.institutions[inst_id]
	return {
		"institution_id": inst_id,
		"partnership_system": inst.partnership_system,
		"max_active_partnerships": inst.max_active_partnerships,
		"descent_rule": inst.descent_rule,
		"residence_rule": inst.residence_rule,
		"marriage_rule": inst.marriage_rule,
		"social_parent_rule": inst.social_parent_rule,
		"care_rule": inst.care_rule,
		"inheritance_rule": inst.inheritance_rule,
	}


func _ingest_event(ev: Dictionary) -> void:
	var et := str(ev.get("type", ""))
	var source := str(ev.get("source", WorldHistory.SOURCE_NATURAL))
	var player := source == WorldHistory.SOURCE_PLAYER
	var tick := int(ev.get("tick", 0))
	var event_id := int(ev.get("id", 0))
	var d: Variant = ev.get("data", {})
	if not (d is Dictionary):
		return
	var dd: Dictionary = d
	if et == "clan_institution_changed":
		var cid := int(dd.get("clan_id", -1))
		if cid < 0:
			return
		if player:
			_natural_rules.erase(cid)
			return
		var new_rules: Dictionary = dd.get("new_rules", {}) if dd.get("new_rules", {}) is Dictionary else {}
		if new_rules.is_empty():
			new_rules = _fields_from_institution(str(dd.get("institution_id", "")))
		if not new_rules.is_empty():
			_set_natural_fields(cid, new_rules, tick, event_id)
	elif et == "org_rule_changed":
		var cid2 := int(dd.get("clan_id", dd.get("org_id", -1)))
		if cid2 < 0:
			return
		var rule := str(dd.get("rule", ""))
		if rule == "":
			return
		if player:
			if _natural_rules.has(cid2):
				(_natural_rules[cid2] as Dictionary).erase(rule)
			return
		var rec := _ensure_natural(cid2)
		rec[rule] = {"value": str(dd.get("value", "")), "tick": tick, "event_id": event_id}
	elif et == "clan_created" or et == "clan_formed" or et == "org_split":
		var new_type := str(dd.get("org_type", "clan"))
		if et == "clan_formed":
			new_type = "clan"
		if new_type != "clan":
			return
		var cid3 := int(dd.get("clan_id", dd.get("org_id", -1)))
		if cid3 < 0:
			return
		if player:
			_natural_rules.erase(cid3)
			return
		if et == "clan_created":
			_natural_rules.erase(cid3)
			return
		var inst_id := str(dd.get("institution_id", ""))
		var fields := _fields_from_institution(inst_id)
		if dd.has("descent_rule"):
			fields["descent_rule"] = str(dd["descent_rule"])
		if dd.has("marriage_rule_override") and str(dd["marriage_rule_override"]) != "":
			fields["marriage_rule"] = str(dd["marriage_rule_override"])
		_set_natural_fields(cid3, fields, tick, event_id)
	elif et == "partnership_formed":
		if player:
			return
		var a_id := int(dd.get("a", -1))
		var b_id := int(dd.get("b", -1))
		if a_id < 0 or b_id < 0:
			var ids: Variant = ev.get("agent_ids", [])
			if ids is Array and (ids as Array).size() >= 2:
				a_id = int((ids as Array)[0])
				b_id = int((ids as Array)[1])
		if a_id < 0 or b_id < 0:
			return
		var ca := int(dd.get("clan_a", -1))
		var cb := int(dd.get("clan_b", -1))
		if not dd.has("clan_a") or not dd.has("clan_b"):
			var aa := _agent_by_id(a_id)
			var bb := _agent_by_id(b_id)
			ca = aa.clan_id if aa != null else -1
			cb = bb.clan_id if bb != null else -1
		var key := "%d_%d_%d" % [mini(a_id, b_id), maxi(a_id, b_id), tick]
		_natural_partnerships[key] = {"a": a_id, "b": b_id, "clan_a": ca, "clan_b": cb, "tick": tick, "event_id": event_id}
		_last_natural_partnership_event_id = event_id


func _clan_rules(clan: Clan) -> Dictionary:
	var inst: KinshipInstitution = _society.institution_for_clan(clan.id) if _society != null else null
	var marriage := clan.marriage_rule_override
	if marriage == "" and inst != null:
		marriage = inst.marriage_rule
	var descent := clan.descent_rule
	if descent == "" and inst != null:
		descent = inst.descent_rule
	return {
		"institution_id": clan.institution_id,
		"descent_rule": descent,
		"marriage_rule": marriage,
		"residence_rule": inst.residence_rule if inst != null else "",
		"partnership_system": inst.partnership_system if inst != null else "",
		"max_active_partnerships": inst.max_active_partnerships if inst != null else 1,
		"social_parent_rule": inst.social_parent_rule if inst != null else "",
		"care_rule": inst.care_rule if inst != null else "",
		"inheritance_rule": inst.inheritance_rule if inst != null else "",
	}


func _prov(clan_id: int, field: String) -> Dictionary:
	if not _natural_rules.has(clan_id):
		return {}
	var rec: Dictionary = _natural_rules[clan_id]
	return rec.get(field, {})


func _is_natural_rule(clan_id: int, field: String, value: String) -> bool:
	var p := _prov(clan_id, field)
	return not p.is_empty() and str(p.get("value", "")) == value


func _alive_member_ids(clan: Clan, limit: int = 8) -> Array:
	var out: Array = []
	for mid in clan.member_ids:
		var a := _agent_by_id(int(mid))
		if a != null and a.alive:
			out.append(a.id)
			if out.size() >= limit:
				break
	return out


func _rule_findings(def: Dictionary) -> Array:
	var findings: Array = []
	if _society == null:
		return findings
	var fields: Dictionary = def.get("fields", {})
	var cids: Array = _society.clans.keys()
	cids.sort()
	for cid_v in cids:
		var c: Clan = _society.clans[cid_v]
		if not c.is_active():
			continue
		var rules := _clan_rules(c)
		var ok := true
		var ev_id := -1
		for field_v in fields.keys():
			var field := str(field_v)
			var allowed: Array = fields[field_v]
			var val := str(rules.get(field, ""))
			if not allowed.has(val):
				ok = false
				break
			if not _is_natural_rule(c.id, field, val):
				ok = false
				break
			ev_id = maxi(ev_id, int(_prov(c.id, field).get("event_id", -1)))
		if not ok:
			continue
		findings.append({
			"org_type": "clan",
			"org_id": c.id,
			"org_name": c.name,
			"snapshot": rules.duplicate(true),
			"event_id": ev_id,
			"related_org_ids": [c.id],
			"related_agent_ids": _alive_member_ids(c),
		})
	return findings


func _active_care_edges() -> Array:
	var out: Array = []
	if _genealogy == null:
		return out
	for edge_v in _genealogy.edges:
		var e: Dictionary = edge_v
		if str(e["type"]) != Genealogy.TYPE_CARE or int(e["until_tick"]) >= 0:
			continue
		var dep := _agent_by_id(int(e["b"]))
		var cg := _agent_by_id(int(e["a"]))
		if dep == null or cg == null or not dep.alive or not cg.alive:
			continue
		out.append({"edge_id": int(e.get("id", 0)), "caregiver": cg, "dependent": dep, "subtype": str(e.get("subtype", ""))})
	return out


func _care_org(dep: Agent) -> Dictionary:
	var clan_name := "无氏族"
	if _society != null and dep.clan_id >= 0 and _society.clans.has(dep.clan_id):
		clan_name = (_society.clans[dep.clan_id] as Clan).name
	return {"org_type": "clan" if dep.clan_id >= 0 else "none", "org_id": dep.clan_id, "org_name": clan_name}


func _care_findings(def: Dictionary) -> Array:
	var kind := str(def.get("kind", ""))
	var edges := _active_care_edges()
	var findings: Array = []
	if kind == "care_multi":
		var by_dep: Dictionary = {}
		for ev_v in edges:
			var ev: Dictionary = ev_v
			var dep_id := int((ev["dependent"] as Agent).id)
			if not by_dep.has(dep_id):
				by_dep[dep_id] = []
			(by_dep[dep_id] as Array).append(ev)
		var dep_ids: Array = by_dep.keys()
		dep_ids.sort()
		for dep_id_v in dep_ids:
			var list: Array = by_dep[dep_id_v]
			if list.size() < 2:
				continue
			var first: Dictionary = list[0]
			var dep: Agent = first["dependent"]
			var org := _care_org(dep)
			var cg_ids: Array = []
			for item_v in list:
				cg_ids.append(int((item_v as Dictionary)["caregiver"].id))
			findings.append({
				"org_type": org["org_type"], "org_id": org["org_id"], "org_name": org["org_name"],
				"snapshot": {"dependent_id": dep.id, "caregiver_ids": cg_ids, "caregiver_count": cg_ids.size()},
				"event_id": -1, "related_org_ids": [org["org_id"]] if int(org["org_id"]) >= 0 else [],
				"related_agent_ids": [dep.id] + cg_ids,
			})
			break
	elif kind == "care_cross_clan":
		for ev_v in edges:
			var ev2: Dictionary = ev_v
			var dep2: Agent = ev2["dependent"]
			var cg2: Agent = ev2["caregiver"]
			if dep2.clan_id < 0 or cg2.clan_id < 0 or dep2.clan_id == cg2.clan_id:
				continue
			var org2 := _care_org(dep2)
			findings.append({
				"org_type": org2["org_type"], "org_id": org2["org_id"], "org_name": org2["org_name"],
				"snapshot": {"dependent_id": dep2.id, "caregiver_id": cg2.id, "dependent_clan": dep2.clan_id, "caregiver_clan": cg2.clan_id},
				"event_id": -1, "related_org_ids": [dep2.clan_id, cg2.clan_id],
				"related_agent_ids": [dep2.id, cg2.id],
			})
			break
	elif kind == "care_non_bio":
		for ev_v in edges:
			var ev3: Dictionary = ev_v
			var dep3: Agent = ev3["dependent"]
			var cg3: Agent = ev3["caregiver"]
			var bio: Array[int] = _genealogy.biological_parents(dep3.id)
			if bio.has(cg3.id):
				continue
			var org3 := _care_org(dep3)
			findings.append({
				"org_type": org3["org_type"], "org_id": org3["org_id"], "org_name": org3["org_name"],
				"snapshot": {"dependent_id": dep3.id, "caregiver_id": cg3.id, "subtype": str(ev3.get("subtype", ""))},
				"event_id": -1, "related_org_ids": [org3["org_id"]] if int(org3["org_id"]) >= 0 else [],
				"related_agent_ids": [dep3.id, cg3.id],
			})
			break
	elif kind == "care_grandparent":
		for ev_v in edges:
			var ev4: Dictionary = ev_v
			var dep4: Agent = ev4["dependent"]
			var cg4: Agent = ev4["caregiver"]
			var is_gp := false
			for pid in _genealogy.biological_parents(dep4.id):
				for gpid in _genealogy.biological_parents(int(pid)):
					if int(gpid) == cg4.id:
						is_gp = true
						break
				if is_gp:
					break
			if not is_gp:
				continue
			var org4 := _care_org(dep4)
			findings.append({
				"org_type": org4["org_type"], "org_id": org4["org_id"], "org_name": org4["org_name"],
				"snapshot": {"dependent_id": dep4.id, "caregiver_id": cg4.id, "relation": "grandparent"},
				"event_id": -1, "related_org_ids": [org4["org_id"]] if int(org4["org_id"]) >= 0 else [],
				"related_agent_ids": [dep4.id, cg4.id],
			})
			break
	return findings


func _social_parent_findings(subtype_filter: String) -> Array:
	var findings: Array = []
	if _genealogy == null:
		return findings
	for edge_v in _genealogy.edges:
		var e: Dictionary = edge_v
		if str(e["type"]) != Genealogy.TYPE_PARENT_SOCIAL:
			continue
		if str(e.get("subtype", "")) != subtype_filter:
			continue
		var parent := _agent_by_id(int(e["a"]))
		var child := _agent_by_id(int(e["b"]))
		if parent == null or child == null or not parent.alive or not child.alive:
			continue
		var org := _care_org(child)
		findings.append({
			"org_type": org["org_type"], "org_id": org["org_id"], "org_name": org["org_name"],
			"snapshot": {"parent_id": parent.id, "child_id": child.id, "subtype": subtype_filter},
			"event_id": -1, "related_org_ids": [org["org_id"]] if int(org["org_id"]) >= 0 else [],
			"related_agent_ids": [parent.id, child.id],
		})
		break
	return findings


func _tribal_endogamy_findings() -> Array:
	var findings: Array = []
	var threshold := maxi(int(_cfg.get("endogamy_threshold", 2)), 1)
	var by_tribe: Dictionary = {}
	var tribe_agents: Dictionary = {}
	for key_v in _natural_partnerships.keys():
		var info: Dictionary = _natural_partnerships[key_v]
		var ca := int(info.get("clan_a", -1))
		var cb := int(info.get("clan_b", -1))
		if ca < 0 or cb < 0 or ca == cb:
			continue
		var c_a := _active_clan(ca)
		var c_b := _active_clan(cb)
		if c_a == null or c_b == null:
			continue
		var ta := _active_tribe_id(ca)
		var tb := _active_tribe_id(cb)
		if ta < 0 or ta != tb:
			continue
		by_tribe[ta] = int(by_tribe.get(ta, 0)) + 1
		if not tribe_agents.has(ta):
			tribe_agents[ta] = {"clans": {}, "agents": []}
		var rec: Dictionary = tribe_agents[ta]
		(rec["clans"] as Dictionary)[ca] = true
		(rec["clans"] as Dictionary)[cb] = true
		var ags: Array = rec["agents"]
		for aid_v in [int(info.get("a", -1)), int(info.get("b", -1))]:
			if int(aid_v) >= 0 and not ags.has(int(aid_v)) and ags.size() < 8:
				ags.append(int(aid_v))
	var tids: Array = by_tribe.keys()
	tids.sort()
	for tid_v in tids:
		var tid := int(tid_v)
		var count := int(by_tribe[tid_v])
		if count < threshold:
			continue
		var tribe: Tribe = _society.tribes.get(tid, null) if _society != null else null
		if tribe == null or not tribe.is_active():
			continue
		var rec2: Dictionary = tribe_agents[tid]
		var clan_ids: Array = (rec2["clans"] as Dictionary).keys()
		clan_ids.sort()
		findings.append({
			"org_type": "tribe", "org_id": tid, "org_name": tribe.name,
			"snapshot": {"tribe_id": tid, "clan_ids": clan_ids, "marriages": count},
			"event_id": _last_natural_partnership_event_id,
			"related_org_ids": clan_ids,
			"related_agent_ids": rec2["agents"],
		})
	return findings


func _active_clan(clan_id: int) -> Clan:
	if _society == null or clan_id < 0:
		return null
	var c: Clan = _society.clans.get(clan_id, null)
	if c == null or not c.is_active():
		return null
	return c


func _active_tribe_id(clan_id: int) -> int:
	var c := _active_clan(clan_id)
	if c == null or c.tribe_id < 0 or _society == null:
		return -1
	var t: Tribe = _society.tribes.get(c.tribe_id, null)
	if t == null or not t.is_active():
		return -1
	return t.id


func _alliance_findings(def: Dictionary) -> Array:
	var findings: Array = []
	var kind := str(def.get("kind", ""))
	var threshold := maxi(int(_cfg.get("alliance_threshold", 2)), 1)
	if kind == "cross_tribe_marriage":
		threshold = 1
	var pairs: Dictionary = {}
	var pair_agents: Dictionary = {}
	for key_v in _natural_partnerships.keys():
		var info: Dictionary = _natural_partnerships[key_v]
		var ca := int(info.get("clan_a", -1))
		var cb := int(info.get("clan_b", -1))
		if ca < 0 or cb < 0 or ca == cb:
			continue
		var c_a := _active_clan(ca)
		var c_b := _active_clan(cb)
		if c_a == null or c_b == null:
			continue
		if kind == "cross_tribe_marriage":
			var ta := _active_tribe_id(ca)
			var tb := _active_tribe_id(cb)
			if ta < 0 or tb < 0 or ta == tb:
				continue
		var lo := mini(ca, cb)
		var hi := maxi(ca, cb)
		var pkey := "%d_%d" % [lo, hi]
		pairs[pkey] = int(pairs.get(pkey, 0)) + 1
		if not pair_agents.has(pkey):
			pair_agents[pkey] = []
		var agents_list: Array = pair_agents[pkey]
		for aid_v in [int(info.get("a", -1)), int(info.get("b", -1))]:
			if int(aid_v) >= 0 and not agents_list.has(int(aid_v)):
				agents_list.append(int(aid_v))
	var pkeys: Array = pairs.keys()
	pkeys.sort()
	for pk_v in pkeys:
		var count := int(pairs[pk_v])
		if count < threshold:
			continue
		var parts := str(pk_v).split("_")
		var lo2 := int(parts[0])
		var hi2 := int(parts[1])
		var clan_lo := _active_clan(lo2)
		if clan_lo == null:
			continue
		findings.append({
			"org_type": "clan", "org_id": lo2, "org_name": clan_lo.name,
			"snapshot": {"clan_a": lo2, "clan_b": hi2, "marriages": count},
			"event_id": _last_natural_partnership_event_id,
			"related_org_ids": [lo2, hi2],
			"related_agent_ids": (pair_agents.get(pk_v, []) as Array).slice(0, 8),
		})
	return findings


func _evaluate(def: Dictionary, _tick: int) -> Array:
	var kind := str(def.get("kind", ""))
	if kind == "rule":
		return _rule_findings(def)
	if kind == "care_multi" or kind == "care_cross_clan" or kind == "care_non_bio" or kind == "care_grandparent":
		return _care_findings(def)
	if kind == "adoption_parent":
		return _social_parent_findings("adoption")
	if kind == "step_parent":
		return _social_parent_findings("step")
	if kind == "marriage_alliance" or kind == "cross_tribe_marriage":
		return _alliance_findings(def)
	if kind == "tribal_endogamy":
		return _tribal_endogamy_findings()
	return []


func update(tick: int) -> void:
	if _history == null:
		return
	var interval := maxi(int(_cfg.get("check_interval_ticks", 20)), 1)
	if tick <= 0 or tick % interval != 0:
		return
	_process_new_events()
	var stability := maxi(int(_cfg.get("stability_checks", 3)), 1)
	var tps := 20
	if _society != null:
		tps = 20
	var satisfied: Dictionary = {}
	for def_v in DEFINITIONS:
		var def: Dictionary = def_v
		var aid := str(def["id"])
		if unlocked.has(aid):
			continue
		var findings := _evaluate(def, tick)
		for f_v in findings:
			var f: Dictionary = f_v
			var org_id := int(f.get("org_id", -1))
			var key := "%s|%d" % [aid, org_id]
			satisfied[key] = true
			var cand: Dictionary = _candidates.get(key, {"count": 0, "first_tick": tick})
			cand["count"] = int(cand.get("count", 0)) + 1
			cand["last_tick"] = tick
			cand["finding"] = f
			_candidates[key] = cand
			if int(cand["count"]) >= stability:
				_unlock(def, f, tick)
				_candidates.erase(key)
				break
	for key_v in _candidates.keys():
		if not satisfied.has(key_v):
			_candidates.erase(key_v)


func _unlock(def: Dictionary, finding: Dictionary, tick: int) -> void:
	var aid := str(def["id"])
	if unlocked.has(aid):
		return
	var tps := 20
	if _history != null:
		tps = maxi(_history.ticks_per_year, 1)
	var rec := {
		"achievement_id": aid,
		"title": str(def.get("title", aid)),
		"summary": str(def.get("summary", "")),
		"category": str(def.get("category", "")),
		"unlock_tick": tick,
		"unlock_year": tick / tps,
		"organization_type": str(finding.get("org_type", "")),
		"organization_id": int(finding.get("org_id", -1)),
		"organization_name": str(finding.get("org_name", "")),
		"discovery_event_id": int(finding.get("event_id", -1)),
		"snapshot": (finding.get("snapshot", {}) as Dictionary).duplicate(true),
		"source": "natural_evolution",
		"related_organization_ids": (finding.get("related_org_ids", []) as Array).duplicate(),
		"related_agent_ids": (finding.get("related_agent_ids", []) as Array).duplicate(),
	}
	unlocked[aid] = rec
	_pending.append(rec)
	achievement_unlocked.emit(rec)


func _matches_def_now(def: Dictionary, clan: Clan) -> bool:
	if str(def.get("kind", "")) != "rule":
		return false
	var fields: Dictionary = def.get("fields", {})
	var rules := _clan_rules(clan)
	for field_v in fields.keys():
		var field := str(field_v)
		var allowed: Array = fields[field_v]
		if not allowed.has(str(rules.get(field, ""))):
			return false
	return true


## 当前仍采用该制度的组织名称（用于成就详情；不依赖历史归属）。
func current_adopters(achievement_id: String, sim: WorldSimulator) -> Array:
	var out: Array = []
	var def := definition_of(achievement_id)
	if def.is_empty() or sim == null:
		return out
	var society := sim.society_system()
	if str(def.get("kind", "")) == "rule" and society != null:
		var cids: Array = society.clans.keys()
		cids.sort()
		for cid_v in cids:
			var c: Clan = society.clans[cid_v]
			if c.is_active() and _matches_def_now(def, c):
				out.append(c.name)
		return out
	var rec := record_of(achievement_id)
	if not rec.is_empty() and society != null:
		for oid_v in rec.get("related_organization_ids", []):
			var c2: Clan = society.clans.get(int(oid_v), null)
			if c2 != null and c2.is_active():
				out.append(c2.name)
	return out


func build_detail_text(achievement_id: String, sim: WorldSimulator) -> String:
	var def := definition_of(achievement_id)
	if def.is_empty():
		return ""
	var lines: Array[String] = []
	lines.append("%s %s" % [str(def.get("icon", "")), str(def.get("title", ""))])
	lines.append("制度分类：%s" % str(CATEGORY_LABELS.get(str(def.get("category", "")), str(def.get("category", "")))))
	var acad := str(def.get("academic_term", ""))
	if acad != "":
		lines.append("人类学术语：%s" % acad)
	lines.append("")
	lines.append("学术定义：%s" % str(def.get("definition", "")))
	lines.append("")
	lines.append("制度表现（模拟机制）：")
	for m in def.get("mechanics", []):
		lines.append("· %s" % str(m))
	var theory := str(def.get("theory_note", ""))
	if theory != "":
		lines.append("")
		lines.append("理论辨析：%s" % theory)
	if is_unlocked(achievement_id):
		var rec := record_of(achievement_id)
		lines.append("")
		lines.append("本世界的发现：")
		lines.append("第 %d 年，%s首次形成稳定的「%s」安排。" % [int(rec.get("unlock_year", 0)), str(rec.get("organization_name", "")), str(def.get("title", ""))])
		lines.append("首次发现组织：%s · 首次发现时间：第 %d 年" % [str(rec.get("organization_name", "")), int(rec.get("unlock_year", 0))])
		var adopters := current_adopters(achievement_id, sim)
		if not adopters.is_empty():
			lines.append("当前仍采用该制度的组织：%s" % "、".join(adopters))
		elif str(def.get("kind", "")) != "rule":
			var rel_org_names := _related_org_names(rec, sim)
			if not rel_org_names.is_empty():
				lines.append("相关组织：%s" % "、".join(rel_org_names))
		var rel_agents: Array = rec.get("related_agent_ids", [])
		if not rel_agents.is_empty() and sim != null:
			var names: Array[String] = []
			for aid_v in rel_agents:
				var a := sim.find_agent(int(aid_v))
				if a != null:
					names.append(a.display_name())
			if not names.is_empty():
				lines.append("相关成员：%s" % "、".join(names))
	else:
		lines.append("")
		lines.append("尚未发现：%s" % str(def.get("hint", "继续观察社会的自然演化。")))
	return "\n".join(lines)


func _related_org_names(rec: Dictionary, sim: WorldSimulator) -> Array[String]:
	var out: Array[String] = []
	if sim == null:
		return out
	var society := sim.society_system()
	if society == null:
		return out
	for oid_v in rec.get("related_organization_ids", []):
		var c: Clan = society.clans.get(int(oid_v), null)
		if c != null and c.is_active():
			out.append(c.name)
	return out
