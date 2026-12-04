extends RefCounted
class_name BunkerTaxReport
## Receipt for the gold the bunker vacuums in on extraction. The animation reuses
## InterestArrivalPresentation, so this only has to describe the rows and the
## text keys it should show.


static func build(source: Dictionary) -> Dictionary:
	if source.is_empty():
		return {}
	var absorbed := int(source.get("absorbed", 0))
	if absorbed <= 0:
		return {}
	var wave := maxi(1, int(source.get("wave", 1)))
	var taxed := maxi(0, int(source.get("taxed", 0)))
	var net := maxi(0, int(source.get("net", absorbed - taxed)))
	var rate := roundi(float(source.get("rate", 0.0)))
	return {
		"id": "bunker_tax:%d:%d" % [wave, absorbed],
		"wave": wave,
		"steps": [
			{"kind": "gain", "icon": "", "label": L10n.text("ui.bunker.tax.absorbed"),
				"amount": "+%d" % absorbed, "target": absorbed},
			{"kind": "loss", "icon": "", "label": L10n.text("ui.bunker.tax.rate") % rate,
				"amount": "-%d" % taxed, "target": net},
			{"kind": "bonus", "icon": "", "label": L10n.text("ui.bunker.tax.received"),
				"amount": "+%d" % net, "target": net},
		],
		"total": net,
		"combat": absorbed,
		"special": false,
		"auto_deposit": false,
		"heading_key": "ui.bunker.tax.title",
		"heading_key_args": [wave],
		"caption_key": "ui.bunker.tax.received",
		"summary_key": "ui.bunker.tax.summary",
		"summary_key_args": [absorbed, taxed, rate, net],
	}
