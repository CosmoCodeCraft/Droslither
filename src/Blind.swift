import Foundation
import simd

// Evaluation only. No Brain, session, input helper or access to scene objects.
func blindBattery() throws {
    let crop = CGRect(x:0,y:0,width:640,height:480)
    let target = Target(id:0,pid:0,window:crop,crop:crop,displayBounds:crop,display:0,displayPixels:crop.size,inset:15,title:"")
    let layouts:[(Int,Float,Float,Float)] = [(110,4,1,4),(127,6,2,5),(144,5.3,1.6,3.5),(161,7,2.4,5.5)]
    for drive: Float in [0,-0.5,0.5] {
        var impacts=0, food=0, n=0
        var displacement:Float=0, travel:Float=0, turns:Float=0
        for (seed,distance,offset,speed) in layouts {
            for scene:LabScene in [.trail,.frontal,.flank,.crossing,.wall] {
                for mirror in [false,true] where scene != .frontal || !mirror {
                    var c=LabConfig()
                    c.scene=scene; c.seed=seed; c.distance=distance; c.offset=offset; c.speed=speed
                    c.durationMs=3200; c.exposureMs=3200; c.mirror=mirror
                    var p=LabPlant(c), last:Vec?, turn:Float=0
                    while !p.done {
                        turn=filteredTurn(turn,drive,LabPlant.dt)
                        let bearing=try labBearing(p,turn,0,target,&last)
                        p.advance(bearing:bearing)
                    }
                    if scene == .trail { food += p.collected }
                    else { n+=1; if p.collision != nil { impacts+=1 } }
                    travel+=p.travelled; displacement+=simd_length(p.position); turns+=abs(p.heading)/(2*Float.pi)
                }
            }
        }
        print("Null",drive,"hits",impacts,"/",n,"pellets",food,"displacement/path",displacement/travel,"mean rotations",turns/36)
        guard n==28 else { throw Failure("Incomplete control battery") }
    }
}

// Apply the identical delayed plant and bearing filter to the 0.10 layouts.
// Config is the only input to the evaluator. No target or threat selectors.
private struct NullResult: Encodable {
    let seed:Int, scene:LabScene, mirror:Bool, drive:Float
    let hit:Bool, ms:Int, food:Int, path:Float, progress:Float, rotations:Float
    let cells:Int, clearance:Float?
}
func blindScreen() throws {
    let crop = CGRect(x:0,y:0,width:640,height:480)
    let target = Target(id:0,pid:0,window:crop,crop:crop,displayBounds:crop,display:0,displayPixels:crop.size,inset:15,title:"")
    let layouts:[(Int,Float,Float,Float)] = [(222,4.8,0.65,4),(857,6,1.45,5)]
    for (seed,distance,size,speed) in layouts {
        for scene:LabScene in [.barrier,.sweeping,.crossing,.conflict,.parallelFood,.remains,.arc,.forage] {
            for mirror in [false,true] where !mirror || ![LabScene.arc,.forage,.parallelFood].contains(scene) {
                var c=LabConfig()
                c.scene=scene; c.seed=seed; c.distance=distance; c.speed=speed; c.size=size; c.mirror=mirror
                c.durationMs = scene == .arc || scene == .forage ? 10000 : 3000
                c.exposureMs = c.durationMs
                try c.validate()
                for drive:Float in [0,-0.5,0.5] {
                    var p=LabPlant(c), last:Vec?, turn:Float=0
                    var cells=Set<SIMD2<Int32>>()
                    while !p.done {
                        turn=filteredTurn(turn,drive,LabPlant.dt)
                        p.advance(bearing:try labBearing(p,turn,0,target,&last))
                        cells.insert(SIMD2(Int32(floor(p.position.x)),Int32(floor(p.position.y))))
                    }
                    let row=NullResult(seed:seed,scene:scene,mirror:mirror,drive:drive,hit:p.collision != nil,
                        ms:p.elapsed,food:p.collected,path:p.travelled,progress:simd_length(p.position),
                        rotations:p.heading/(2*Float.pi),cells:cells.count,clearance:p.clearance)
                    var bytes=try JSONEncoder().encode(row)
                    bytes.append(10)
                    try FileHandle.standardOutput.write(contentsOf:bytes)
                }
            }
        }
    }
}
