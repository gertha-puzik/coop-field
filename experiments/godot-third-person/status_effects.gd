extends RefCounted

var rules := {
	"rainSeconds": 3.0, "wetRecovery": 10.0, "wetComfort": 7.0,
	"dry1": 60.0, "dry2": 90.0, "dry3": 150.0, "dry4": 200.0,
	"sunDry": 30.0, "shelterDry": 30.0, "sandDry": 15.0,
	"trailSpeed": 5.0, "nuggetSpeed": 10.0, "nuggetDuration": 30.0,
	"order": ["wet", "trail", "shelter", "nugget"],
}
var wet := 0.0
var trail := false
var shelter := false
var nugget_until := 0
var rain_source := true

func stage() -> int:
	return ceili(wet / 25.0)

func remaining() -> float:
	return maxf(0.0, float(nugget_until - Time.get_ticks_msec()) / 1000.0)

func local_wet(delta: float, immersion: float, weather: int, sand: bool) -> void:
	var floor_level := ceili(immersion * 4.0) * 25.0
	if floor_level > wet:
		rain_source = false
	wet = maxf(wet, floor_level)
	if weather == 2 and not shelter:
		rain_source = true
		wet = minf(100.0, wet + delta / float(rules.rainSeconds))
		return
	var time := delta
	if weather == 0:
		time /= 1.0 - float(rules.sunDry) / 100.0
	if shelter:
		time /= 1.0 - float(rules.shelterDry) / 100.0
	if sand:
		time /= 1.0 - float(rules.sandDry) / 100.0
	while wet > floor_level and time > 0.0:
		var lower := maxf(floor_level, float(stage() - 1) * 25.0)
		var rate := 25.0 / float(rules["dry%d" % stage()])
		var until_lower := (wet - lower) / rate
		if time >= until_lower:
			wet = lower
			time -= until_lower
		else:
			wet -= time * rate
			break

func modifier() -> float:
	return (float(rules.trailSpeed) if trail else 0.0) + (float(rules.nuggetSpeed) if remaining() > 0.0 else 0.0)

func caption(id: String) -> String:
	match id:
		"wet":
			return ["Влажный", "Мокрый", "Промокший", "Насквозь мокрый"][clampi(stage() - 1, 0, 3)]
		"trail":
			return "Лёгкий шаг"
		"shelter":
			return "В укрытии"
		_:
			return "Бонус от наггетса"

func active(id: String) -> bool:
	match id:
		"wet": return wet > 0.0
		"trail": return trail
		"shelter": return shelter
		"nugget": return remaining() > 0.0
	return false

func summary(id: String) -> String:
	match id:
		"wet": return "Восстановление энергии −%s%%\nКомфорт −%s п. п." % [stage() * float(rules.wetRecovery), stage() * float(rules.wetComfort)]
		"trail": return "Скорость передвижения +%s%%" % rules.trailSpeed
		"shelter": return "Время высыхания −%s%%" % rules.shelterDry
		_: return "Скорость передвижения +%s%%" % rules.nuggetSpeed

func description(id: String) -> String:
	match id:
		"wet": return "Шерсть промокла. Влажность снижается, когда кот обсыхает."
		"trail": return "На размеченной тропе лапы скользят меньше."
		"shelter": return "Укрытие защищает от дождя."
		_: return "Наггетс временно ускоряет передвижение."

func source(id: String) -> String:
	match id:
		"wet": return "Дождь" if rain_source else "Водоём"
		"trail": return "Зона «Тропа»"
		"shelter": return "Укрытие"
		_: return "Предмет «Наггетс»"
