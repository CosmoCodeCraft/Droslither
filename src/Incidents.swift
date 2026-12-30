import Foundation

// Only projected geometry enters the recorder. No images, connection proofs,
// browser strings, window names, clipboard contents or session authorization.
struct IncidentGeometry: Encodable {
    let frameID: Int
    let capture: Double
    let sequence: Int?
    let sourceTime: Double?
    let player: Int?
    let camera: [Float]?
    let radius: Float?
    let opponents: [Int]?
    let diameters: [Float]?
    let heading, aim: Float?
    let size: [Int]
    let head, forward: Vec?
    let scale: Float
    let food: [FoodParticle]
    let bodies, rim, uncertain, provisional: [Vec]
    let owners: [Int]
    let rejection: String?
    let truncated: Bool
    let omittedFood, skippedBodies: Int?
    init(_ f:CapturedFrame,_ scene:VisionReading,_ snapshot:SafariSnapshot?) {
        let w = scene.world
        frameID=f.id; capture=f.time; sequence=scene.worldSequence; sourceTime=scene.worldTime
        player=snapshot?.player; camera=snapshot?.camera; radius=snapshot?.radius
        opponents=snapshot?.ids; diameters=snapshot?.widths
        heading=scene.browserHeading; aim=scene.browserAim
        size=[scene.width,scene.height]; head=scene.head; forward=scene.forward; scale=scene.scale
        food=Array(w.food.prefix(2400)); bodies=Array(w.foreign.sectors.prefix(128))
        owners=Array(w.foreign.owners.prefix(128)); rim=Array(w.boundary.sectors.prefix(128))
        uncertain=Array(w.foreign.uncertainSectors.prefix(128)); provisional=Array(w.boundary.provisionalSectors.prefix(128))
        truncated=w.food.count>2400 || [w.foreign.sectors,w.boundary.sectors,w.foreign.uncertainSectors,
            w.boundary.provisionalSectors].contains { $0.count>128 }
        rejection=scene.rejection
        omittedFood=snapshot?.omittedFood; skippedBodies=snapshot?.skippedBodies
    }
}

struct IncidentEvent: Encodable {
    let time: Double
    let kind: String
    var geometry: IncidentGeometry?
    var neural: NeuralSample?
    var drive: [Vec]?
    var command: MotorSample?
    var confirmation: MouseConfirmation?
    var message: String?
    var cursorVerified: Bool?
    var safariIssue: SafariIssue?
}

private struct IncidentHeader: Codable {
    let schema:Int
    let sessionID:UUID
    let settings:Settings
    let dynamics:String
    let reason:String
    let unix:Double
    let truncated:Bool
    let version:String
}

final class IncidentBuffer: @unchecked Sendable {
    static let folder = Telemetry.url.deletingLastPathComponent().appendingPathComponent("Incidents")
    private let folder:URL
    private let writer=DispatchQueue(label:"local.droslither.incidents",qos:.utility)
    private let lock=NSLock()
    private var rows=[IncidentEvent]()
    private var pending=0
    private var truncated=false
    private var recording=false
    init(folder:URL=IncidentBuffer.folder) { self.folder=folder }
    func enable(_ flag:Bool) {
        lock.withLock { recording=flag; rows.removeAll(); truncated=false }
    }
    func append(_ row:IncidentEvent) {
        lock.withLock {
            guard recording else { return }
            rows.append(row)
            var n=max(0,rows.count-4096)
            while n<rows.count && rows[n].time<row.time-12 { n+=1 }
            if n>0 { rows.removeFirst(n); truncated=true }
        }
    }
    func batch(_ o:NeuralOutput) {
        let d=o.observation.scene.drive
        append(IncidentEvent(time:o.finished,kind:"batch",neural:NeuralSample(o),drive:[d.food,d.threat,d.flow]))
    }
    func snapshot(session:UUID, settings:Settings, dynamics:String, reason:String,
                  completion:@escaping @Sendable (Bool)->Void) {
        lock.lock()
        guard recording, !rows.isEmpty, pending<2 else { lock.unlock(); completion(false); return }
        let snapshot=rows
        let meta=IncidentHeader(schema:1,sessionID:session,settings:settings,dynamics:dynamics,reason:reason,
            unix:Date().timeIntervalSince1970,truncated:truncated,
            version:Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "dev")
        pending+=1
        lock.unlock()
        writer.async { [self] in
            defer { lock.withLock { pending-=1 } }
            let fm=FileManager.default
            let temp=folder.appendingPathComponent(".partial-"+UUID().uuidString)
            do {
                try fm.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                guard fm.createFile(atPath:temp.path,contents:nil,attributes:[.posixPermissions:0o600]) else {
                    throw Failure("Не удалось создать файл эпизода.")
                }
                let handle=try FileHandle(forWritingTo:temp)
                defer { try? handle.close() }
                let encoder=JSONEncoder()
                var bytes=0
                func line<T:Encodable>(_ record:T) throws {
                    var data=try encoder.encode(record)
                    data.append(10); bytes+=data.count
                    guard bytes<=128*1024*1024 else { throw Failure("Превышен размер эпизода.") }
                    try handle.write(contentsOf:data)
                }
                try line(meta)
                for row in snapshot { try line(row) }
                try handle.close()
                let file=folder.appendingPathComponent("incident-\(Int(meta.unix*1000))-\(UUID().uuidString).jsonl")
                try fm.moveItem(at:temp,to:file)
                let files=try fm.contentsOfDirectory(atPath:folder.path).filter {
                    $0.hasPrefix("incident-") && $0.hasSuffix(".jsonl") && UUID(uuidString:String($0.dropLast(6).suffix(36))) != nil
                }.sorted()
                for name in files.dropLast(5) { try fm.removeItem(at:folder.appendingPathComponent(name)) }
                completion(true)
            } catch {
                try? fm.removeItem(at:temp)
                completion(false)
            }
        }
    }
    func flush() { writer.sync {} }
}

private struct ReplayRow:Decodable {
    struct Neural:Decodable {
        let batchID,batchSimMs:Int
        let steering:Float
        let dynamics:String
        let motionOnsetHz:Float?
    }
    let kind:String
    let drive:[Vec]?
    let neural:Neural?
}

func incidentReplay(_ args:[String]) throws {
    guard (1...2).contains(args.count) else { throw Failure("Укажите файл и при необходимости профиль exact или legacy.") }
    let file=try FileHandle(forReadingFrom:URL(fileURLWithPath:args[0]))
    defer { try? file.close() }
    guard try file.seekToEnd()<=128*1024*1024 else { throw Failure("Файл слишком большой.") }
    try file.seek(toOffset:0)
    let data=try file.readToEnd() ?? Data()
    let lines=data.split(separator:10)
    guard let header=lines.first, lines.count<=4097 else { throw Failure("Неверная длина записи.") }
    let decoder=JSONDecoder()
    let meta=try decoder.decode(IncidentHeader.self,from:Data(header))
    let selected=args.count==2 ? args[1] : meta.dynamics
    guard meta.schema==1, ["legacy","exact"].contains(selected) else { throw Failure("Неизвестный формат или профиль.") }
    var config=LabConfig(dynamics:selected)
    let brain=try Brain(Bundle.main.resourceURL!,settings:meta.settings)
    var last:Int?, count=0
    var delta=0.0
    for line in lines.dropFirst() {
        let row=try decoder.decode(ReplayRow.self,from:Data(line))
        if row.kind=="pause" { brain.pause() }
        if row.kind=="reset" { brain.reset() }
        if row.kind != "batch" { continue }
        guard let n=row.neural else { throw Failure("Нет нейронной серии.") }
        if count == 0 {
            config.motionOnset = n.motionOnsetHz
            try config.validate()
            brain.configureLab(config)
            brain.reset()
        }
        guard n.motionOnsetHz==config.motionOnset, n.dynamics==meta.dynamics, let d=row.drive, d.count==3,
              last.map({ n.batchID == $0+1 }) ?? true, (1...42).contains(n.batchSimMs),
              let reading=brain.step(Drive(food:d[0],threat:d[1],flow:d[2]),render:false,fixedSteps:Int32(n.batchSimMs))
        else { throw Failure("Пропущена или повреждена серия нейронных данных.") }
        last=n.batchID; count+=1
        delta+=Double(abs(reading.angle-n.steering))
        print(n.batchID,n.steering,reading.angle,reading.groupSpikes)
    }
    guard count>0 else { throw Failure("Нет данных симуляции.") }
    print("Open-loop input replay from rest",selected,"batches",count,"mean absolute steering difference",delta/Double(count),"window truncated",meta.truncated)
}

import CoreVideo
func incidentProbe() throws {
    let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:dir) }
    let recorder=IncidentBuffer(folder:dir)
    recorder.enable(true)
    let settings=try Settings.load()
    let brain=try Brain(Bundle.main.resourceURL!,settings:settings)
    brain.configureLab(LabConfig(dynamics:"exact")); brain.reset()
    let id=UUID()
    var pixel:CVPixelBuffer?
    CVPixelBufferCreate(nil,64,64,kCVPixelFormatType_32BGRA,nil,&pixel)
    guard let pixel else { throw Failure("Frame allocation") }
    recorder.append(IncidentEvent(time:0,kind:"expired"))
    for i in 0..<12 {
        let time=30+Double(i)*0.02
        let f=CapturedFrame(pixels:pixel,time:time,id:i)
        let drive=Drive(food:Vec(0.11,0.65))
        let scene=VisionReading(head:.zero,forward:Vec(1,0),tracked:false,poseTime:time,world:.empty,hud:[],scale:10,
            foodBySide:.zero,foreignBySide:.zero,boundaryBySide:.zero,loomingBySide:.zero,drive:drive,foodSectors:[],
            obstacleStimuli:[],menu:false,width:64,height:64)
        let observation=ObservedFrame(frame:f,scene:scene,generation:id)
        recorder.append(IncidentEvent(time:time,kind:"world",geometry:IncidentGeometry(f,scene,nil)))
        guard let reading=brain.step(drive,render:false,fixedSteps:20) else { throw Failure("Metal batch") }
        recorder.batch(NeuralOutput(observation:observation,reading:reading,started:time,finished:time+0.01,totalBatches:i+1,totalSimMs:20*(i+1)))
    }
    recorder.snapshot(session:id,settings:settings,dynamics:"exact",reason:"probe") { _ in }
    recorder.flush()
    guard let file=try FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil).first,
          try Data(contentsOf:file).split(separator:10).count==25 else { throw Failure("Incident retention failed") }
    try incidentReplay([file.path])
    try incidentReplay([file.path,"legacy"])
}
