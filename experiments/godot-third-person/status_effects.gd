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
var exposure := 0.0
var weather_now := 1
var on_sand := false
var wind_modifier := 0.0
var wind_effect := ""
var wind_dry := 0.0
var rain_exposure := 0.0
var drying_allowed := true
var weather_comfort := 0.0
var storm_wet := 1.0

func ordered_ids() -> Array:
	return rules.order + ["tailwind", "headwind", "wind_dry", "storm"]

func apply_wind(target: float, drying: float, delta: float) -> void:
	wind_modifier = lerpf(wind_modifier, target, 1.0 - exp(-5.0 * delta))
	wind_dry = drying
	if absf(wind_modifier) < 0.25:
		wind_effect = ""
	elif wind_modifier >= 0.6:
		wind_effect = "tailwind"
	elif wind_modifier <= -0.6:
		wind_effect = "headwind"


func stage() -> int:
	return ceili(wet / 25.0)

func remaining() -> float:
	return maxf(0.0, float(nugget_until - Time.get_ticks_msec()) / 1000.0)

func local_wet(delta: float, immersion: float, weather: int, sand: bool, rain_scale := -1.0) -> void:
	var floor_level := ceili(immersion * 4.0) * 25.0
	if floor_level > wet:
		rain_source = false
	wet = maxf(wet, floor_level)
	var rain := rain_scale if rain_scale >= 0.0 else (1.0 if weather == 2 and not shelter else 0.0)
	if rain > 0.0:
		rain_source = true
		wet = minf(100.0, wet + delta * rain / float(rules.rainSeconds))
		return
	if not drying_allowed:
		return
	var time := delta / drying_factor(weather, sand)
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
	return wind_modifier + (float(rules.trailSpeed) if trail else 0.0) + (float(rules.nuggetSpeed) if remaining() > 0.0 else 0.0)

func caption(id: String) -> String:
	match id:
		"wet":
			return ["Влажный", "Мокрый", "Промокший", "Насквозь мокрый"][clampi(stage() - 1, 0, 3)]
		"trail":
			return "Лёгкий шаг"
		"shelter": return "В укрытии"
		"tailwind": return "Попутный ветер"
		"headwind": return "Сопротивление ветра"
		"wind_dry": return "Ускоренное высыхание"
		"storm": return "Под грозой"
		_:
			return "Бонус от наггетса"

func active(id: String) -> bool:
	match id:
		"wet": return wet > 0.0
		"trail": return trail
		"shelter": return shelter
		"nugget": return remaining() > 0.0
		"tailwind", "headwind": return wind_effect == id
		"wind_dry": return wet > 0.0 and exposure <= 0.0 and drying_allowed and wind_dry > 0.0
		"storm": return weather_comfort > 0.0
	return false

func summary(id: String) -> String:
	match id:
		"wet": return "Восстановление энергии −%s%%\nКомфорт −%s п. п." % [stage() * float(rules.wetRecovery), stage() * float(rules.wetComfort)]
		"trail": return "Скорость передвижения +%s%%" % rules.trailSpeed
		"shelter": return "Защита от непогоды"
		"tailwind", "headwind": return "Скорость передвижения %+.1f%%" % wind_modifier
		"wind_dry": return "Скорость высыхания +%s%%" % wind_dry
		"storm": return "Комфорт −%.2f п. п./мин.\nСкорость намокания ×%.2f" % [weather_comfort, storm_wet]
		_: return "Скорость передвижения +%s%%" % rules.nuggetSpeed

func description(id: String) -> String:
	match id:
		"wet": return "Шерсть промокла. Влажность снижается, когда кот обсыхает."
		"trail": return "На размеченной тропе лапы скользят меньше."
		"shelter": return "Укрытие ослабляет воздействие погоды."
		"tailwind": return "Ветер дует вдоль движения."
		"headwind": return "Измените направление или найдите защиту от ветра."
		"wind_dry": return "Сухой ветер ускоряет высыхание шерсти."
		"storm": return "Найдите укрытие, чтобы перестать намокать."
		_: return "Наггетс временно ускоряет передвижение."

func source(id: String) -> String:
	match id:
		"wet": return ("Гроза" if weather_now == 4 else "Дождь") if rain_source else "Водоём"
		"trail": return "Зона «Тропа»"
		"shelter": return "Укрытие"
		"tailwind", "headwind", "wind_dry": return "Ветер"
		"storm": return "Гроза"
		_: return "Предмет «Наггетс»"

func drying_factor(weather: int, sand: bool) -> float:
	return ((1.0 - float(rules.sunDry) / 100.0) if weather == 0 else 1.0) * (
		(1.0 - float(rules.shelterDry) / 100.0) if shelter else 1.0) * (
		(1.0 - float(rules.sandDry) / 100.0) if sand else 1.0) / (1.0 + wind_dry / 100.0)

func drying_seconds() -> float:
	var seconds := 0.0
	for index in range(1, stage() + 1):
		seconds += clampf((wet - 25.0 * (index - 1)) / 25.0, 0.0, 1.0) * float(rules["dry%d" % index])
	return seconds * drying_factor(weather_now, on_sand)

func expiration(id: String) -> String:
	match id:
		"wet":
			if exposure > 0.0:
				return "До высыхания · выйдите из воды"
			if rain_exposure > 0.0 or ((weather_now == 2 or weather_now == 4) and not shelter):
				return "До высыхания · найдите укрытие от дождя"
			if not drying_allowed:
				return "До высыхания · найдите сухое укрытие"
			return "До высыхания ≈ " + clock_text(drying_seconds())
		"nugget": return "Истечёт через " + clock_text(remaining())
		"trail": return "Исчезнет при выходе с тропы"
		"tailwind", "headwind": return "Пока ветер дует вдоль движения"
		"wind_dry": return "До высыхания или смены погоды"
		"storm": return "До укрытия или окончания грозы"
		_: return "Исчезнет при выходе из укрытия"

static func clock_text(value: float) -> String:
	var seconds := ceili(maxf(0.0, value))
	return "%d:%02d" % [floori(seconds / 60.0), seconds % 60]
