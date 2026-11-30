extends RefCounted
## Which clothes show on a character model. Every body file holds the three work outfits
## (Craftsman, Fixer, Dealer) and one two-piece suit; the suit is tinted per wearer.
const JOBS := ["Craftsman", "Fixer", "Dealer"]
const OUTFITS := ["Work", "Suit"]
const SUIT := {
	"Craftsman": { "cloth": Color(0.2, 0.2, 0.22), "tie": Color(0.07, 0.2, 0.13) },      # charcoal, green tie
	"Fixer": { "cloth": Color(0.022, 0.022, 0.028), "tie": Color(0.4, 0.03, 0.05) },      # black, red tie
	"Dealer": { "cloth": Color(0.035, 0.055, 0.15), "tie": Color(0.6, 0.44, 0.1) },       # navy, gold tie
}


static func dress(model: Node3D, job: String, outfit: String, cloth = null, tie = null, hat := true) -> Array:
	## shows the chosen clothes, hides the rest; returns the meshes that are showing (for body_fix)
	var showing := []
	var suit_cloth: Color = cloth if cloth != null else SUIT[job].cloth
	var suit_tie: Color = tie if tie != null else SUIT[job].tie
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var nm := String(mi.name)
		var set_name := ""
		for j in JOBS + ["Suit"]:
			if nm.begins_with(j + "_"):
				set_name = j
		if set_name != "":
			mi.visible = (set_name == "Suit") if outfit == "Suit" else (set_name == job)
			if nm.ends_with("_Hat") and not hat:
				mi.visible = false
		if set_name == "Suit" and mi.visible:
			for s in mi.mesh.get_surface_count():
				var m: Material = mi.mesh.surface_get_material(s)
				if m == null or not (m is StandardMaterial3D):
					continue
				var col = null
				match String(m.resource_name):
					"Suit_M_Jacket", "Suit_M_Legs", "Suit_M_LegsBand": col = suit_cloth
					"Suit_M_Lapel": col = suit_cloth.darkened(0.3)
					"Suit_M_Tie": col = suit_tie
					"Suit_M_TieKnot": col = suit_tie.darkened(0.25)
				if col != null:
					var dup: StandardMaterial3D = m.duplicate()
					dup.albedo_color = col
					mi.set_surface_override_material(s, dup)
		if mi.visible and mi.skin != null:
			showing.append(mi)
	return showing
