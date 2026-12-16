还差一层核心设计。当前项目能编排一次攻击的弹形和命中效果，Noita 则允许玩家决定一次出手读哪些法术、哪些法术同发、哪些法术被带到另一个位置释放。 这几个决定组合起来，才让同一组法术能搭出不同的武器。现有的分裂和巨弹已经证明「换序改变行为」在本作里成立，下一步是把这种能力扩展到整次施法。
Noita 的法杖是怎么被编程的
我沿着 Wiki 的基础指南、抽取和机枪杖配方核对了一遍。最关键的是把槽位顺序、单次出手和整轮施法分开理解。以下用火球、冰弹举例，假设法杖非乱序、基础施放数为 1、法力充足。 法杖机制指南 · 抽取详解
槽位排列	实际发生的事	玩家控制了什么
火球 → 冰弹	第一次出手放火球，第二次放冰弹，读完进入整轮充能。	出手顺序
二重施放 → 火球 → 冰弹	二重要求再抽两项，火球与冰弹在一次出手中同发。	哪些动作同时执行
二重施放 → 范围修正 → 火球 → 冰弹	范围修正自身会继续抽取。两种法术进入同一个施法块，范围修正作用于这个块中支持该修正的效果。	修正影响哪一组动作
触发快弹 → 范围修正 → 火球 → 冰弹	第一次发射快弹，火球和范围修正一起成为它的载荷。快弹触发时，在自身位置放火球。冰弹留给下一次出手。	在哪里、何时执行，以及内外层各吃什么修正


这里最容易误解的是修正作用域。Noita 的多数投射修正作用于本次预载形成的整个施法块，有时连块中先读到的投射物也会受影响。触发器会创建一个独立的子施法块，里面的修正与外层隔开。因此，「修正只作用于后面最近的一个法术」可以是本作采用的简化规则，但会少掉一项有价值的构筑能力：用同一个修正同时影响多个动作，再把某一组隔离到载荷里。 施法块与触发分隔 · 触发类型

高手的深度也来自编排能改变节奏和效率。例如载荷法术对单次施放延迟的影响可以被隔离在触发块里，对整轮充能的影响仍会计入。链锯能把当前施法块的延迟置零，并降低整轮充能。玩家由此可以用低耗法术加时序编排，组出续航很强的速射杖。回绕、条件法术和复制则是更高阶的指令，在基础规则建立后才有意义。 机枪杖指南 · 链锯 · 条件法术
当前项目还差哪些设计
优先级	缺少的设计	当前实现卡在哪里
核心	槽位能放独立动作	出手先由武器身份决定是射箭、喷火还是砸地。黑洞、冰刺等卷轴能生成新效果，但仍从既有攻击的命中派发出来。玩家无法安排「第一发射箭，第二发直接放黑洞」。现有武器动作可以作为默认装配的法术，再逐步接入可替换、可同发的动作体系。 [施法入口 (line 155)](/E:/project/godot-project/infinite-build-dome-survival/scripts/weapons/active_weapon_casting.gd:155) · [效果派发 (line 133)](/E:/project/godot-project/infinite-build-dome-survival/scripts/effects/combat_effect_world.gd:133)
核心	读取位置和施法块	每次出手会重新读取整套附魔。环射与巨弹已经能让换序改变弹形，但「多投」增加的是同一个动作的弹体数。还缺一条通用规则，决定这次读取几个动作、下一次从哪里接着读，以及修正只在当前块生效还是进入载荷。 [施法状态 (line 20)](/E:/project/godot-project/infinite-build-dome-survival/scripts/weapons/active_weapon_casting.gd:20) · [弹形构建 (line 27)](/E:/project/godot-project/infinite-build-dome-survival/scripts/weapons/attack_pattern_plan.gd:27) · [附魔属性汇总 (line 512)](/E:/project/godot-project/infinite-build-dome-survival/scripts/weapons/weapon_instance.gd:512)
核心	可替换的触发时机和载荷	分裂已能让子弹接着执行后面的附魔，战锤也有地面触发。这些能力各自写在武器和效果里。缺的是统一表达「载体发生某件事 → 在该位置执行一组法术」。例如让箭在撞墙或飞行结束时释放火球，或者让火球再携带一层载荷。 [分裂续接 (line 107)](/E:/project/godot-project/infinite-build-dome-survival/scripts/weapons/damage_event.gd:107) · [地面触发 (line 178)](/E:/project/godot-project/infinite-build-dome-survival/scripts/effects/combat_effect_world.gd:178) · [投射物终止 (line 185)](/E:/project/godot-project/infinite-build-dome-survival/scripts/weapons/projectile_instance.gd:185)
构筑深度	施法顺序能改变节奏与续航	当前负重是装备约束，武器冷却主要决定出手频率。还缺独立的发与发之间的间隔、读完整轮后的充能，以及法术各自对消耗和时序的贡献。我会先做两段时序，再用法力与回蓝区分持续和爆发；资源不足时，工作台和战斗反馈需要让玩家知道实际会放出什么。 [当前冷却 (line 225)](/E:/project/godot-project/infinite-build-dome-survival/scripts/weapons/weapon_instance.gd:225) · [负重结算 (line 373)](/E:/project/godot-project/infinite-build-dome-survival/scripts/weapons/weapon_loadout.gd:373) · Noita 法杖属性
上手体验	能在工作台看懂结果并立即试射	工作台已有装填、换序和分裂提示。新的预览应该显示「第一发、第二发、整轮充能」，并在载体下面展开载荷。新手放一张就能试射，换一格就能看到差异。高手可以核对修正归属、触发地点和整轮消耗。 [当前工作台 (line 190)](/E:/project/godot-project/infinite-build-dome-survival/scripts/ui/enchantment_workbench.gd:190)


空间联动应该让配方有更多用途。 Noita 的黑洞会沿路径吞噬地形，所以「给黑洞加速」能改变挖掘距离。项目里的黑洞主要吸引并伤害敌人，普通投射物也没有把场景道具纳入同一条碰撞路径。第一版可以做得很小：一类能挡弹、也能被爆破打碎的岩障。让「命中释放」用于打怪，让「撞障碍释放」用于开路。玩家能从同一套触发规则推导出两种用途，价值比再加几组风、火、冰之间的专属反应更直接。 Noita 黑洞 · [项目黑洞 (line 97)](/E:/project/godot-project/infinite-build-dome-survival/scripts/effects/black_hole_effect.gd:97) · [投射物碰撞层 (line 96)](/E:/project/godot-project/infinite-build-dome-survival/scripts/weapons/projectile_instance.gd:96) · [障碍碰撞层 (line 6)](/E:/project/godot-project/infinite-build-dome-survival/scripts/battle/battle_terrain_obstacle.gd:6)
第一版怎么判断做对了
用一把武器、两种独立法术、一张双重施放、一张范围修正、一个可换触发条件的载体，在工作台里把上面四种配方都搭出来。进战斗后再验证同一个载荷既能打怪，也能打碎岩障。这已经覆盖了新手的第一步和进阶玩家的第一个组合发现。现有改造稿的 cast / modifier / trigger / control 可以作为条目类型，执行模型需要以状态化抽取、施法块、载荷为中心。 [现有改造稿 (line 88)](/E:/project/godot-project/infinite-build-dome-survival/docs/main/rework_spell_program_destructible_scene_20261204.md:88)

结合性能报告，首版就应给每次出手设置统一的派生上限。高级构筑的强度可以来自把重载荷准确送到目标、缩短循环或节省法力。这些都能让高手明显更强，也给项目留出控制连锁结算量的空间。 [性能现状 (line 9)](/E:/project/godot-project/infinite-build-dome-survival/performance_status.md:9)