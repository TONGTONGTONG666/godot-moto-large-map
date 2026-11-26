"""Build editable traffic models. Dimensions and part origins match RegionalTrafficArt."""
from math import cos, sin, pi, sqrt, tau
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_street_650 import material

OUTPUT = Path(__file__).resolve().parents[1] / "assets/models/traffic"
MODELS = {"Sedan": (1.82, 1.43, 4.48), "SUV": (1.94, 1.68, 4.82),
          "Pickup": (2.10, 1.82, 5.30), "Van": (2.10, 2.21, 5.30)}


class Part:
    def __init__(self, name):
        self.name = name
        self.points = []
        self.faces = []
        self.finishes = []

    def loft(self, rings, finish, closed=True, caps=True, end_finish=None):
        base = len(self.points)
        count = len(rings[0])
        for ring in rings:
            self.points.extend((x, -z, y) for x, y, z in ring)
        for row in range(len(rings)-1):
            for col in range(count if closed else count-1):
                following = (col+1) % count
                start = base + row*count
                self.faces.append((start+col, start+following, start+count+following, start+count+col))
                self.finishes.append(finish(row, col) if callable(finish) else finish)
        if closed and caps:
            for row in (0, len(rings)-1):
                self.faces.append(tuple(base+row*count+i for i in range(count)))
                self.finishes.append(end_finish or (finish(row, 0) if callable(finish) else finish))

    def bar(self, start, end, radius, finish, depth=None, steps=10):
        axis = (Vector(end)-Vector(start)).normalized()
        tangent = axis.cross(Vector((0, 1, 0)) if abs(axis.y)<.9 else Vector((1, 0, 0))).normalized()
        normal = axis.cross(tangent)
        self.loft([[Vector(center) + tangent * (cos(i*tau/steps)*radius)
                    + normal * (sin(i*tau/steps)*(depth or radius)) for i in range(steps)]
                   for center in (start, end)], finish)

    def box(self, center, size, finish, bevel=.14):
        x, y, z = center
        w, h, d = [v*.5 for v in size]
        outline = [(-1,-1+bevel),(-1+bevel,-1),(1-bevel,-1),(1,-1+bevel),
                   (1,1-bevel),(1-bevel,1),(-1+bevel,1),(-1,1-bevel)]
        self.loft([[(x+a*w*scale, y+b*h*scale, z+c*d) for a,b in outline]
                   for c,scale in [(-1,.91),(-.79,1),(.79,1),(1,.91)]], finish)

    def bake(self, finishes):
        mesh = bpy.data.meshes.new(self.name)
        mesh.from_pydata(self.points, [], self.faces)
        names = list(dict.fromkeys(self.finishes))
        for name in names:
            mesh.materials.append(finishes[name])
        for poly, name in zip(mesh.polygons, self.finishes):
            poly.material_index = names.index(name)
            poly.use_smooth = len(poly.vertices)==4
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(mesh)
        bm.free()
        obj = bpy.data.objects.new(self.name, mesh)
        bpy.context.collection.objects.link(obj)


def sample(stations, distance):
    for left, right in zip(stations, stations[1:]):
        if distance <= right[0]:
            blend = max(0, (distance-left[0])/(right[0]-left[0]))
            return [a+(b-a)*blend for a,b in zip(left[1:],right[1:])]
    return stations[-1][1:]


def make_body(kind, dimensions, finishes, town=False):
    width, height, length = dimensions
    half = width*.5
    nose, tail = -length*.5, length*.5
    axles = (-1.24,1.27) if town else (nose+.78,tail-.82)
    radius = .326 if town else (.32 if kind=="Sedan" else .36)
    hub = .317 if town else radius
    suffix = "Town" if town else ""
    body = Part("Shell"+suffix)
    detail = Part("Detail"+suffix)
    stop = Part("Brake"+suffix)
    signals = [Part("Left"+suffix),Part("Right"+suffix)]
    shoulder = height*(.55 if kind=="Van" else .61)
    shoulder = max(shoulder,hub+radius+.13)
    form = [(-1,.72,-.17),(-.975,.89,-.14),(-.91,.97,-.08),(-.72,1,0),
            (-.40,.997,.013),(0,.988,.005),(.55,1,.025),(.89,.99,.015),(.98,.93,-.035),(1,.81,-.066)]
    clearance = radius+.055
    sections = {fraction*length*.5 for fraction,*_ in form}
    for axle in axles:
        sections.update(axle+cos(i*pi/24)*clearance for i in range(25))
        sections.update([axle-clearance-.024,axle+clearance+.024])
    rings = []
    for station in sorted(sections):
        factor, rise = sample(form,station/(length*.5))
        wide = half*factor
        offset = min(abs(station-axle) for axle in axles)
        bottom = hub+sqrt(max(0,clearance**2-offset**2)) if offset <= clearance+.00001 else .22
        top = max(shoulder+rise,bottom+.075)
        side = [(wide*.71,.22),(wide*.78,bottom-.018),(wide*.96,bottom),
                (wide,bottom+.027),(wide*1.003,top-.062),(wide*.98,top-.017),
                (wide*.90,top+.013),(wide*.61,top+.034)]
        bend=.16*max(0,(abs(station)/(length*.5)-.82)/.18)**2
        rings.append([(x,y,station-(1 if station>0 else -1)*bend*(x/half)**2)
                      for x,y in side+[(-x,y) for x,y in reversed(side)]])
    body.loft(rings,lambda row,col:"Trim" if col in (0,14,15) else "Paint",end_finish="Paint")
    cabin_form = {
        "Sedan":[(-.55,.04),(-.48,.20),(-.20,.89),(-.10,.99),(.28,.98),(.42,.84),(.74,.04)],
        "SUV":[(-.57,.04),(-.51,.22),(-.27,.91),(-.20,.99),(.62,1),(.74,.94),(.88,.40),(.90,.04)],
        "Pickup":[(-.55,.04),(-.48,.21),(-.27,.92),(-.19,1),(.26,.99),(.32,.91),(.36,.10),(.36+.01,.04)],
        "Van":[(-.83,.04),(-.79,.28),(-.57,.94),(-.50,.99),(.80,1),(.91,.96),(.95,.84),(.965,.04)]
    }[kind]
    def section(fraction):
        high = sample(cabin_form,fraction)[0]
        belt = shoulder+sample(form,fraction)[1]+.016
        top = belt+high*(height-belt)
        base_width = half*(.91-.08*abs(fraction)**3)
        crown = base_width*(1-(.15 if kind in ("Van","SUV") else .22)*high)
        sweep = -.125 if fraction<-.15 else .105 if fraction>.38 else 0
        return [(x,y,fraction*length*.5+sweep*(1-(abs(x)/base_width)**2)) for x,y in [
            (-base_width,belt-.011),(-base_width*.995,belt+.011),(-crown,top-.023*high),
            (-crown*.94,top),(-crown*.54,top+.011*high),(0,top+.016*high),
            (crown*.54,top+.011*high),(crown*.94,top),(crown,top-.023*high),
            (base_width*.995,belt+.011),(base_width,belt-.011)]]
    stations = sorted({v[0] for v in cabin_form}|{(a[0]+b[0])*.5 for a,b in zip(cabin_form,cabin_form[1:])}
                      |{-.035,-.004,.32,.345} )
    def cabin_material(row,col):
        fraction=stations[min(row,len(stations)-1)]
        if col in (1,8):
            if -.035<=fraction<-.004 or .32<=fraction<.345:
                return "Trim"
            if kind=="Van" and fraction>.20:
                return "Paint"
            return "Glass"
        if 3<=col<=6 and (fraction<cabin_form[2][0] or
                (fraction>=cabin_form[-3][0] and kind in ("Sedan","SUV"))):
            return "Glass"
        return "Paint"
    body.loft([section(station) for station in stations], cabin_material)
    detail.box((0,shoulder+.047,-length*.14),(width*.80,.069,length*.23),"Trim")
    detail.box((0,shoulder+.042,length*.12),(width*.82,.060,length*.31),"Seat")
    for sign in (-1,1):
        for station in (-.34,.41):
            detail.box((sign*half*.46, shoulder+.10,station),(.36,.24,.17),"Seat",.38)
            detail.box((sign*half*.46, shoulder+.245,station+.05),(.19,.13,.12),"Seat",.48)
        for start,end in zip(stations,stations[1:]):
            low,high=section(start)[0],section(end)[0]
            detail.bar((sign*abs(low[0]),low[1]+.009,low[2]),(sign*abs(high[0]),high[1]+.009,high[2]),
                       .008,"Trim",.012,8)
        for fraction in (-.40,-.027,.48 if kind!="Pickup" else .31):
            position=fraction*length*.5
            points=[]
            for rise,shift in [(1,.0),(.91,.005),(.72,.015),(.43,.022),(.16,.037),(.08,.065)]:
                station=position+shift
                factor,lift=sample(form,station/(length*.5))
                top=shoulder+lift
                y=.22+(top-.22)*rise
                profile=[(.22,.96),(.247,1),(top-.062,1.003),(top-.017,.98),(top+.013,.90)]
                surface_x=sample(profile,y)[0]*factor*half+.0006
                points.append((surface_x,y,station))
            for a,b in zip(points,points[1:]):
                detail.bar((a[0]*sign,a[1],a[2]),(b[0]*sign,b[1],b[2]),.0032,"Trim",steps=6)
        for station in (-.05,.53) if kind!="Pickup" else (-.06,.38):
            detail.box((sign*half*.999,shoulder-.084,station),(.026,.031,.155),"Metal")
        mirror=(sign*(half+.052),shoulder+.14,-length*.158)
        detail.bar((sign*half*.89,shoulder+.048,mirror[2]+.04),mirror,.029,"Trim")
        detail.box(mirror,(.18,.095,.14),"Paint",.38)
        detail.box((mirror[0],mirror[1],mirror[2]+.071),(.145,.068,.012),"Metal")
        detail.bar((sign*half*.97,.284,axles[0]+clearance+.04),
                   (sign*half*.97,.284,axles[1]-clearance-.04),.025,"Trim")
    if kind=="Pickup":
        bed_center=(length*.19+tail-.11)*.5
        detail.box((0,shoulder+.042,bed_center),(width*.86,.046,(tail-.11-length*.19)),"Trim")
        for sign in (-1,1):
            detail.box((sign*half*.93,shoulder+.078,bed_center),(.099,.15,tail-.11-length*.19),"Paint")
        detail.box((0,shoulder+.066,tail-.13),(width*.90,.14,.10),"Paint")
    for end,sign in ((nose,-1),(tail,1)):
        base_y = shoulder+(-.21 if sign<0 else -.145)
        apron=[]
        for u in (-1,-.94,-.83,-.66,-.40,0,.40,.66,.83,.94,1):
            x=u*half*.97
            depth=.012-.23*abs(u)**3
            low=.223+.036*abs(u)**2
            top=base_y-.035+.031*abs(u)**2
            apron.append([(x,y,end+sign*(depth+offset)) for y,offset in [
                (low,-.14),(low,-.010),(low+.044,.016),(low+.094,.022),
                (top-.034,.018),(top,-.018),(top,-.14)]])
        body.loft(apron,"Paint")
        center_y=.39 if sign<0 else .32
        inlet_width=width*(.68 if sign<0 else .52)
        inlet_height=.19 if sign<0 else .09
        detail.box((0,center_y,end+sign*.027),(inlet_width,inlet_height,.065),"Trim",.44)
        if sign<0:
            for row in (-1,0,1):
                detail.box((0,center_y+row*.040,end+sign*.065),(inlet_width*(.88-.07*abs(row)),.009,.012),"Seat")
        for side in (-1,1):
            detail.box((side*half*.74,.405,end-sign*.030),(.135,.113,.033),"Trim",.44)
        if sign<0:
            detail.box((0,base_y-.065,end+sign*.012),(width*.58,.133,.041),"Trim",.40)
            for row in range(4):
                detail.box((0,base_y-.113+row*.033,end-.033),(width*(.52-.018*abs(row-1)),.010,.011),"Metal")
        else:
            detail.box((0,base_y-.077,end+.010),(.19,.034,.025),"Trim",.40)
        detail.box((0,.424,end+sign*.076),(.41,.108,.025),"Plate")
        for mark in range(6):
            detail.box(((mark-2.5)*.039,.425,end+sign*.090),(.015,.049,.006),"Trim")
        for index,side in enumerate((-1,1)):
            cx=side*half*.67
            cy=base_y+.045
            def wrap(u):
                return .010+.143*((u+1)*.5)**2
            def face(depth,scale):
                return [(cx+side*u*half*.275*scale, cy+v*.065*scale+u*.027,
                         end-sign*wrap(u)+sign*depth)
                        for u,v in [(-1,-.40),(-.83,-1),(.72,-.76),(1,-.19),(.92,.83),(.60,1),(-.85,.65)]]
            body.loft([face(-.09,1.09),face(.011,1.06),face(.023,1.03)],"Paint")
            detail.loft([face(.039,1),face(.031,.84),face(.025,.49)],"Metal" if sign<0 else "Tail",caps=False)
            detail.loft([face(.049,1),face(.063,.88)],"Lens" if sign<0 else "RedLens")
            if sign>0:
                body.bar((cx-side*.15,cy-.022,end+sign*.032),(cx+side*.15,cy,end-sign*.063),.012,"Tail")
                detail.bar((cx-side*.14,cy-.032,end+.041),(cx-side*.052,cy-.026,end+.030),
                           .010,"Lens",.014,12)
            for u in (-.45,.31):
                center=cx+side*u*half*.24
                z=end-sign*wrap(u)
                detail.bar((center,cy,z+sign*.030),(center,cy,z+sign*.044),.039,"Metal",steps=24)
                detail.bar((center,cy,z+sign*.045),(center,cy,z+sign*.053),.024,
                           "Head" if sign<0 else "Tail",steps=18)
            source=body if sign<0 else stop
            points=[(cx+side*u*half*.25,cy+.027+u*.023,end+sign*(.062-wrap(u))) for u in (-.80,-.24,.29,.83)]
            for a,b in zip(points,points[1:]):
                source.bar(a,b,.008 if sign<0 else .012,"Head" if sign<0 else "Stop")
            signals[index].box((cx+side*.155,cy+.014,end+sign*(.069-wrap(.65))),(.050,.024,.012),"Amber")
    for part in [body,detail,stop,*signals]:
        part.bake(finishes)
    distant=Part("DistantWheels"+suffix)
    for side in (-1,1):
        lateral=side*(.84 if town else width*.5-.111)
        for axle in axles:
            distant.loft([[(lateral+side*x*radius,hub+radius*r*cos(step*tau/14),
                            axle+radius*r*sin(step*tau/14)) for step in range(14)]
                          for x,r in [(-.28,.87),(-.20,1),(.20,1),(.29,.87),(.31,.62)]],
                         "Tire",end_finish="Seat")
    distant.bake(finishes)


def wheel(finishes):
    part=Part("Wheel")
    def ring(x,radius):
        return [(x,radius*cos(i*tau/48),radius*sin(i*tau/48)) for i in range(48)]
    part.loft([ring(x,r) for x,r in [(-.30,.63),(-.32,.83),(-.26,.975),(-.17,1),
                                      (.17,1),(.27,.974),(.32,.86),(.30,.68)]],"Tire",caps=False)
    part.loft([ring(x,r) for x,r in [(.306,.72),(.325,.71),(.324,.66),(.16,.59)]],"Metal",caps=False)
    part.bar((.14,0,0),(.18,0,0),.62,"Seat",steps=40)
    for index in range(10):
        angle=index*tau/10
        for sweep in (-.09,.08):
            part.bar((.31,.17*cos(angle),.17*sin(angle)),(.30,.67*cos(angle+sweep),.67*sin(angle+sweep)),
                     .039,"Metal",.024,6)
    part.bar((.22,0,0),(.345,0,0),.18,"Metal",steps=20)
    part.bake(finishes)


def main():
    sources=OUTPUT/"source"
    sources.mkdir(parents=True,exist_ok=True)
    (sources/".gdignore").touch()
    for kind, dimensions in MODELS.items():
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.context.preferences.filepaths.save_version=0
        finishes={name:material(name,*spec) for name,spec in {
            "Paint":("496778",.48,.23,.82),"Trim":("25292B",.17,.39),"Seat":("37393B",.05,.62),
            "Glass":("354B54",.36,.14,.74),"Metal":("B9C1C2",.83,.28),"Tire":("242628",0,.84),
            "Lens":("B4CBCF",.06,.10,.80),"RedLens":("AB2030",.12,.17,.82),"Plate":("C6C6B9",.22,.44),
            "Head":("D7D9CA",.16,.18),"Tail":("8F1F2B",.16,.24),"Stop":("F84232",.0,.22,0,2.3),
            "Amber":("FFA42B",0,.26,0,1.8)}.items()}
        for name,alpha in (("Glass",.91),("Lens",.19),("RedLens",.42)):
            finishes[name].node_tree.nodes.get("Principled BSDF").inputs["Alpha"].default_value=alpha
        make_body(kind,dimensions,finishes)
        if kind in ("Sedan","SUV"):
            make_body(kind,(1.76,1.463,4.8 if kind=="SUV" else 4.25),finishes,True)
        wheel(finishes)
        bpy.ops.wm.save_as_mainfile(filepath=str(sources/(kind.lower()+".blend")))
        bpy.ops.export_scene.gltf(filepath=str(OUTPUT/(kind.lower()+".glb")),export_format="GLB",export_yup=True)


if __name__=="__main__":
    main()
