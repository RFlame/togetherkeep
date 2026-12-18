import XCTest
final class Visual: XCTestCase {
    @MainActor func testScreens() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-service.endpoint", "http://127.0.0.1:18851","-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launch()
        let dir=URL(fileURLWithPath:NSHomeDirectory()).appendingPathComponent("Documents")
        try FileManager.default.createDirectory(at:dir, withIntermediateDirectories:true)
        func file(_ s:String)->URL { dir.appendingPathComponent(s) }
        func write(_ s:String,_ t:String) throws {try t.write(to:file(s),atomically:true,encoding:.utf8)}
        func wait(_ t:Double) { RunLoop.current.run(until:Date().addingTimeInterval(t)) }
        func xy(_ a:[String],_ i:Int)->XCUICoordinate {
            let start=app.coordinate(withNormalizedOffset:CGVector(dx:0,dy:0))
            return start.withOffset(CGVector(dx:Double(a[i])!,dy:Double(a[i+1])!))
        }
        try write("visual-ready", "ready")
        let until=Date().addingTimeInterval(3400)
        while Date()<until {
            guard let cmd=try? String(contentsOf:file("request"), encoding:.utf8) else {wait(0.25); continue}
            try FileManager.default.removeItem(at:file("request"))
            for line in cmd.components(separatedBy:"\n") {
                let a=line.components(separatedBy:" ")
                if app.state != .runningForeground && a[0] != "end" {try write("done","background");break}
                switch a[0] {
                case "end": return
                case "wait":wait(Double(a[1])!)
                case "tap":xy(a,1).tap()
                case "press":xy(a,1).press(forDuration:0.86)
                case "swipe":xy(a,1).press(forDuration:0.06,thenDragTo:xy(a,3))
                case "button":
                    let b=app.buttons[a[1]].firstMatch
                    if b.waitForExistence(timeout:2) && b.isHittable {b.tap()} else {try write("miss",a[1])}
                case "login":
                    guard app.textFields["服务地址"].value as? String == "http://127.0.0.1:18851" else {try write("miss","endpoint");break}
                    let u=app.textFields["用户名"],p=app.secureTextFields["密码"]
                    u.tap();u.typeText("qi18");p.tap();p.typeText(a[1]);app.buttons["login.submit"].tap()
                case "shot":
                    wait(0.8)
                    try XCUIScreen.main.screenshot().pngRepresentation.write(to:file("i-"+a[1]+".png"),options:.atomic)
                case "tree":try write("tree",app.debugDescription)
                default:break
                }
            }
            try write("done","ok")
        }
    }
}
