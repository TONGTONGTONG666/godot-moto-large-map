extends RefCounted
## Nose rings are Z and Y offsets from the lamp, half-width as a fraction of body width, and half-height.
## Flank sections pair a shoulder and hem (body-width fraction, height above seat, fraction from front axle to rear).
## Stripe coordinates are the first and exclusive last section, followed by the strip from shoulder to hem.
## Tail offsets are length in meters, height in meters, and tip half-width as a fraction of seat half-width.
## Faces store the mask width and height relative to the front rim, followed by upper flare.
## Lamps store their X and Y offsets and half extents in meters.

const SHAPES := {
	"yamaha_yzf_r3": {
		"nose": [Vector4(-.026, .005, .47, .045), Vector4(.013, .017, .51, .061),
			Vector4(.101, .023, .53, .067), Vector4(.197, -.003, .46, .061)],
		"flank": [
			[Vector3(.48, .147, .062), Vector3(.45, .069, .150)],
			[Vector3(.53, .129, .141), Vector3(.49, -.043, .249)],
			[Vector3(.54, .081, .233), Vector3(.48, -.276, .345)],
			[Vector3(.54, .039, .328), Vector3(.43, -.355, .415)],
			[Vector3(.46, -.003, .410), Vector3(.39, -.254, .486)],
			[Vector3(.38, -.076, .485), Vector3(.35, -.145, .508)],
		],
		"roundness": .53, "relief": .024, "stripe": Vector3i(1, 5, 2), "trim_from": 4,
		"vent": Vector2i(3, 3), "belly": Vector4(-.351, .43, .336, .479),
		"tail": Vector3(.018, -.013, .51),
	},
	"kawasaki_ninja500": {
		"nose": [Vector4(-.024, .009, .51, .053), Vector4(.035, .027, .57, .068),
			Vector4(.128, .026, .56, .074), Vector4(.214, -.010, .47, .062)],
		"flank": [
			[Vector3(.51, .159, .061), Vector3(.45, .061, .164)],
			[Vector3(.57, .142, .149), Vector3(.51, -.076, .265)],
			[Vector3(.59, .104, .244), Vector3(.53, -.303, .345)],
			[Vector3(.55, .056, .335), Vector3(.49, -.364, .435)],
			[Vector3(.49, .016, .435), Vector3(.43, -.316, .530)],
			[Vector3(.41, -.019, .500), Vector3(.38, -.174, .552)],
		],
		"roundness": .62, "relief": .030, "stripe": Vector3i(1, 5, 1), "trim_from": 5,
		"vent": Vector2i(2, 3), "belly": Vector4(-.361, .49, .336, .530),
		"tail": Vector3(.022, .005, .63),
	},
	"kawasaki_zx4rr": {
		"nose": [Vector4(-.026, .013, .49, .050), Vector4(.026, .024, .61, .065),
			Vector4(.107, .021, .61, .077), Vector4(.202, -.011, .53, .067)],
		"flank": [
			[Vector3(.56, .156, .058), Vector3(.50, .055, .160)],
			[Vector3(.62, .133, .143), Vector3(.57, -.084, .253)],
			[Vector3(.61, .092, .237), Vector3(.52, -.318, .341)],
			[Vector3(.59, .054, .338), Vector3(.46, -.402, .413)],
			[Vector3(.53, .025, .433), Vector3(.44, -.377, .530)],
			[Vector3(.47, -.045, .515), Vector3(.39, -.211, .561)],
		],
		"roundness": .48, "relief": .032, "stripe": Vector3i(1, 5, 3), "trim_from": 5,
		"vent": Vector2i(2, 2), "belly": Vector4(-.39, .46, .333, .545),
		"tail": Vector3(-.016, .024, .55),
	},
	"suzuki_gsx8r": {
		"nose": [Vector4(-.019, .017, .35, .077), Vector4(.039, .014, .42, .082),
			Vector4(.143, .012, .51, .075), Vector4(.217, -.009, .48, .069)],
		"flank": [
			[Vector3(.35, .158, .055), Vector3(.41, .017, .151)],
			[Vector3(.49, .140, .138), Vector3(.49, -.065, .266)],
			[Vector3(.60, .101, .220), Vector3(.54, -.310, .343)],
			[Vector3(.57, .057, .337), Vector3(.45, -.337, .407)],
			[Vector3(.44, .018, .435), Vector3(.38, -.198, .471)],
			[Vector3(.37, -.044, .484), Vector3(.36, -.117, .495)],
		],
		"roundness": .44, "relief": .031, "stripe": Vector3i(0, 5, 2), "trim_from": 4,
		"vent": Vector2i(2, 3), "belly": Vector4(-.344, .46, .345, .497),
		"tail": Vector3(.025, -.008, .69),
	},
	"suzuki_hayabusa": {
		"nose": [Vector4(-.038, .006, .304, .103), Vector4(.006, .017, .427, .111),
			Vector4(.076, .021, .56, .113), Vector4(.137, .023, .62, .102),
			Vector4(.194, .027, .60, .087)],
		"flank": [
			[Vector3(.59, .143, .117), Vector3(.53, -.050, .193)],
			[Vector3(.63, .108, .181), Vector3(.60, -.164, .289)],
			[Vector3(.64, .061, .248), Vector3(.58, -.369, .351)],
			[Vector3(.61, .038, .324), Vector3(.52, -.424, .421)],
			[Vector3(.56, .040, .400), Vector3(.47, -.412, .502)],
			[Vector3(.50, .020, .484), Vector3(.43, -.322, .572)],
			[Vector3(.42, -.058, .547), Vector3(.38, -.199, .597)],
		],
		"roundness": .96, "relief": .045, "stripe": Vector3i(2, 7, 4), "trim_from": 6,
		"vent": Vector2i(4, 2), "belly": Vector4(-.414, .51, .336, .573),
		"tail": Vector3(.102, .014, .78),
	},
	"honda_xl750_transalp": {
		"nose": [Vector4(-.027, .006, .51, .068), Vector4(.029, .009, .56, .079),
			Vector4(.094, -.008, .56, .088), Vector4(.148, -.018, .55, .096)],
		"face": Vector3(.87, .72, .14),
		"lamps": [Vector4(-.067, .009, .050, .018), Vector4(.067, .009, .050, .018),
			Vector4(0, -.024, .023, .012)],
		"flank": [
			[Vector3(.59, .217, .147), Vector3(.54, .045, .195)],
			[Vector3(.64, .200, .225), Vector3(.55, -.153, .277)],
			[Vector3(.61, .165, .305), Vector3(.54, -.227, .346)],
			[Vector3(.54, .122, .376), Vector3(.48, -.185, .417)],
			[Vector3(.38, .064, .460), Vector3(.40, -.083, .476)],
		],
		"roundness": .61, "relief": .036, "stripe": Vector3i(1, 5, 3), "trim_from": 5,
		"vent": Vector2i(2, 2), "tail": Vector3(.013, -.013, .63),
	},
	"yamaha_tenere700": {
		"nose": [Vector4(-.024, .002, .43, .105), Vector4(.028, -.007, .46, .112),
			Vector4(.092, -.018, .49, .111), Vector4(.144, -.021, .50, .111)],
		"face": Vector3(.87, .89, .07),
		"lamps": [Vector4(-.039, .038, .029, .025), Vector4(.039, .038, .029, .025),
			Vector4(-.039, -.034, .029, .024), Vector4(.039, -.034, .029, .024)],
		"flank": [
			[Vector3(.54, .290, .147), Vector3(.56, .121, .190)],
			[Vector3(.58, .239, .211), Vector3(.60, -.032, .267)],
			[Vector3(.57, .175, .284), Vector3(.55, -.198, .345)],
			[Vector3(.52, .109, .347), Vector3(.47, -.238, .416)],
			[Vector3(.37, .043, .433), Vector3(.38, -.107, .473)],
		],
		"roundness": .44, "relief": .025, "stripe": Vector3i(1, 5, 1), "trim_from": 4,
		"vent": Vector2i(2, 3), "tail": Vector3(-.029, -.004, .51),
	},
	"suzuki_vstrom800de": {
		"nose": [Vector4(-.024, .016, .37, .104), Vector4(.032, .008, .49, .104),
			Vector4(.100, -.008, .55, .098), Vector4(.154, -.021, .56, .098)],
		"face": Vector3(.65, .83, .11),
		"lamps": [Vector4(0, .036, .038, .025), Vector4(0, -.036, .034, .022)],
		"flank": [
			[Vector3(.61, .229, .145), Vector3(.59, .043, .198)],
			[Vector3(.66, .223, .223), Vector3(.62, -.088, .269)],
			[Vector3(.64, .182, .299), Vector3(.57, -.250, .359)],
			[Vector3(.55, .120, .373), Vector3(.49, -.224, .443)],
			[Vector3(.44, .063, .445), Vector3(.40, -.078, .482)],
		],
		"roundness": .48, "relief": .039, "stripe": Vector3i(1, 5, 2), "trim_from": 4,
		"vent": Vector2i(2, 3), "tail": Vector3(.055, .009, .75),
	},
	"yamaha_tracer9": {
		"nose": [Vector4(-.026, .006, .58, .064), Vector4(.035, .017, .66, .083),
			Vector4(.088, .014, .64, .093), Vector4(.142, -.007, .61, .095)],
		"face": Vector3(.91, .84, .19),
		"lamps": [Vector4(-.100, .024, .079, .009), Vector4(.100, .024, .079, .009),
			Vector4(-.076, -.021, .032, .017), Vector4(.076, -.021, .032, .017)],
		"flank": [
			[Vector3(.66, .239, .142), Vector3(.61, .017, .186)],
			[Vector3(.68, .211, .224), Vector3(.65, -.116, .263)],
			[Vector3(.66, .162, .301), Vector3(.59, -.259, .353)],
			[Vector3(.55, .108, .374), Vector3(.50, -.208, .438)],
			[Vector3(.41, .049, .452), Vector3(.41, -.101, .484)],
		],
		"roundness": .48, "relief": .041, "stripe": Vector3i(1, 4, 1), "trim_from": 4,
		"vent": Vector2i(2, 3), "tail": Vector3(.087, .011, .73),
	},
	"kawasaki_versys650": {
		"nose": [Vector4(-.024, -.003, .56, .076), Vector4(.032, .011, .64, .091),
			Vector4(.098, .009, .67, .108), Vector4(.151, -.006, .65, .104)],
		"face": Vector3(.88, .79, .09),
		"lamps": [Vector4(-.092, .006, .067, .031), Vector4(.092, .006, .067, .031)],
		"flank": [
			[Vector3(.69, .225, .153), Vector3(.63, .028, .197)],
			[Vector3(.71, .194, .226), Vector3(.64, -.151, .267)],
			[Vector3(.68, .159, .305), Vector3(.60, -.288, .358)],
			[Vector3(.59, .112, .370), Vector3(.54, -.299, .438)],
			[Vector3(.49, .064, .433), Vector3(.47, -.214, .492)],
			[Vector3(.38, .021, .488), Vector3(.40, -.080, .512)],
		],
		"roundness": .73, "relief": .043, "stripe": Vector3i(1, 6, 4), "trim_from": 5,
		"vent": Vector2i(2, 2), "tail": Vector3(.073, .000, .84),
	},
	"honda_xr150l": {
		"nose": [Vector4(-.030, .002, .468, .069), Vector4(.010, .001, .48, .070),
			Vector4(.048, -.003, .47, .067), Vector4(.097, -.012, .38, .052)],
		"face": Vector3(.86, .74, .05), "roundness": .34,
		"lamps": [Vector4(0, .003, .075, .035)],
	},
	"honda_crf300l": {
		"nose": [Vector4(-.030, -.013, .428, .083), Vector4(.016, -.022, .49, .100),
			Vector4(.059, -.021, .45, .092), Vector4(.116, -.031, .34, .065)],
		"face": Vector3(.83, .71, .25), "roundness": .48,
		"lamps": [Vector4(-.038, .011, .029, .014), Vector4(.038, .011, .029, .014),
			Vector4(0, -.020, .023, .011)],
	},
	"yamaha_tw200": {
		"nose": [Vector4(-.028, -.004, .40, .063), Vector4(.017, -.005, .43, .069),
			Vector4(.055, -.016, .41, .064), Vector4(.110, -.022, .37, .048)],
		"face": Vector3(.90, .79, .02), "roundness": .28,
		"lamps": [Vector4(0, .001, .076, .038)],
	},
	"suzuki_dr_z4sm": {
		"nose": [Vector4(-.030, -.010, .416, .091), Vector4(.020, -.016, .49, .101),
			Vector4(.065, -.028, .45, .088), Vector4(.112, -.030, .34, .055)],
		"face": Vector3(.88, .82, .29), "roundness": .46,
		"lamps": [Vector4(0, .024, .061, .009), Vector4(0, -.018, .033, .019)],
	},
}

const FALLBACKS := {"sport": "yamaha_yzf_r3", "adv": "honda_xl750_transalp", "touring": "kawasaki_versys650"}

static func for_model(id: String, kind: String) -> Dictionary:
	return SHAPES.get(id, SHAPES[FALLBACKS[kind]])
