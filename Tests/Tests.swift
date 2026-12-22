import AppKit
@main struct Tests {
    static func main() async {
        testShortcuts()
        await testUpdates()
        try! testHistory()
        let json = #"[{"usedPercent":28,"windowMinutes":300,"resetsAt":"2025-12-04T19:15:00Z"},{"usedPercent":59,"windowMinutes":10080},{"usedPercent":110}]"#
        let w = Report.parse(Data(json.utf8))
        precondition(w.count == 2 && w[0].label == "Session" && w[1].label == "Weekly")
        precondition(w[0].countdown(w[0].reset!.addingTimeInterval(-3660)) == "1h 1m")
        precondition(w[0].countdown(w[0].reset!) == "Due")
        precondition(w[1].countdown(Date()) == "—")
        for s in ["", "[]", "[{}]", "{}"] {
            precondition(Report.parse(Data(s.utf8)).isEmpty)
        }
        let sample = #"{"other":"PRIVATE","rate_limits":{"five_hour":{"used_percentage":19,"resets_at":1800000000}}}"#
        let reduced = Snapshot.reduce(Data(sample.utf8))!
        precondition(!String(decoding:reduced,as:UTF8.self).contains("PRIVATE"))
        precondition(Report.parse(reduced).first?.usedPercent == 19)
        precondition(Snapshot.reduce(Data("{}".utf8)) == nil)
        precondition(Login.decrypt("djEwDPX9WX9vtVCmIp0jAkvjAQ==", password:"peanuts") == "test.token")
        precondition(Login.decrypt("djEwDPX9WX9vtVCmIp0jAkvjAQ==", password:"wrong") != "test.token")
        precondition(Login.decrypt("bm90djEw", password:"peanuts") == nil)
        let vault = #"{"version":1,"cursor-accounts":"{\"active\":\"b\",\"accounts\":{\"a\":{\"cursor-access-token\":\"A\"},\"b\":{\"cursor-access-token\":\"B\"}}}"}"#
        precondition(Login.activeBotSecret(Data(vault.utf8)) == "B")
        precondition(Login.activeBotSecret(Data(#"{"cursor-accounts":"{\"active\":null,\"accounts\":{}}"}"#.utf8)) == nil)
        let build = Login.buildWindows(Data(#"{"billingCycleStart":"1798761600000","billingCycleEnd":"1801440000000","planUsage":{"totalPercentUsed":12.5,"limit":2000}}"#.utf8))
        precondition(build.count == 1 && build[0].usedPercent == 12.5 && build[0].label == "Monthly" && build[0].reset != nil)
        precondition(Login.buildWindows(Data(#"{"planUsage":{"includedSpend":500,"limit":2000}}"#.utf8)).first?.usedPercent == 25)
        precondition(Login.buildWindows(Data("{}".utf8)).isEmpty)
        let cycle = #""billingCycleStart":"1798761600000","billingCycleEnd":"1801440000000""#
        let pools = Login.buildWindows(Data("{\(cycle),\"planUsage\":{\"autoPercentUsed\":40,\"apiPercentUsed\":0,\"totalPercentUsed\":32}}".utf8))
        precondition(pools.map(\.label) == ["First-party","Other models"] && pools.map(\.usedPercent) == [40,0] && pools.allSatisfy { $0.reset != nil })
        let weeklyPlan = Data(#"{"planInfo":{"includedUsagePeriod":"INCLUDED_USAGE_PERIOD_WEEKLY","includedUsageResetsAt":"1799000000000"}}"#.utf8)
        let single = Login.buildWindows(Data("{\(cycle),\"planUsage\":{\"autoPercentUsed\":12}}".utf8),plan:weeklyPlan)
        precondition(single.map(\.label) == ["Weekly"] && single[0].usedPercent == 12 && single[0].reset == Date(timeIntervalSince1970:1799000000))
        let bot = Login.botWindows(Data(#"{"usagePercent":130,"currentPeriodStart":"2026-12-14T00:00:00Z","nextResetTimestampUtc":"2026-12-21T00:00:00.123Z"}"#.utf8))
        precondition(bot.count == 1 && bot[0].usedPercent == 100 && bot[0].label == "Weekly")
        precondition(Login.botWindows(Data(#"{"usagePercent":5,"usesPooledEnterpriseAllowance":true}"#.utf8)).isEmpty)
        let old = "h." + Data(#"{"exp":1000}"#.utf8).base64EncodedString().replacingOccurrences(of:"=",with:"") + ".s"
        precondition(Login.isExpired(old) && !Login.isExpired(old,now:Date(timeIntervalSince1970:999)) && !Login.isExpired("opaque"))
        let row = [Window(usedPercent:1,windowMinutes:nil,resetsAt:nil)]
        func source(_ name:String,_ result:Result<String,Login.Problem>) -> Login.Source { .init(name:name) { _ in try result.get() } }
        func via(_ a:Login.Source,_ b:Login.Source) async -> String {
            switch await Login.read([a,b],interactive:false,usage:{ _ in row }) {
            case .success(let r): return r.source
            case .failure(let p): return "\(p)"
            }
        }
        let results = [await via(source("desktop",.success("t")),source("cli",.success("t"))),
                       await via(source("desktop",.failure(.signedOut)),source("cli",.success("t"))),
                       await via(source("desktop",.success(old)),source("cli",.success("t"))),
                       await via(source("desktop",.failure(.needsPermission)),source("cli",.failure(.signedOut)))]
        precondition(results == ["desktop","cli","cli","needsPermission"])
        let now = ISO8601DateFormatter().date(from:"2026-12-17T07:00:00Z")!
        let report = "You are using your subscription\n\nCurrent session: 7% used · 52m of 5h · resets Dec 17 at 7:40pm (Asia/Seoul)\nCurrent week (all models): 86% used · day 7 of 7 · resets Jan 2 at 6pm (Asia/Seoul)\nCurrent week (Opus): 3% used\n\nLast 24h\n  96%  Review"
        let claude = ClaudeCLI.parse(report,now:now)
        precondition(claude.map(\.label) == ["Session","Weekly","Opus"] && claude.map(\.usedPercent) == [7,86,3])
        precondition(claude[0].resetsAt == "2026-12-17T10:40:00Z" && claude[1].resetsAt == "2027-01-02T09:00:00Z" && claude[2].reset == nil)
        precondition(ClaudeCLI.parse("Not logged in").isEmpty)
        func codex(_ text:String) -> Result<[Window],Codex.Problem>? { Codex.parse(Data(text.utf8)) }
        precondition(codex(#"{"id":1,"result":{}}"#) == nil && codex(#"{"method":"account/rateLimits/updated","params":{}}"#) == nil)
        let limits = try! codex(#"{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":36,"windowDurationMins":300,"resetsAt":1800000000},"secondary":{"usedPercent":61,"windowDurationMins":10080,"resetsAt":null}}}}"#)!.get()
        precondition(limits.map(\.label) == ["Session","Weekly"] && limits.map(\.usedPercent) == [36,61] && limits[0].reset == Date(timeIntervalSince1970:1800000000) && limits[1].reset == nil)
        let several = try! codex(#"{"id":2,"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":1,"windowDurationMins":10080}},"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":1,"windowDurationMins":10080}},"mini":{"limitName":"Mini","primary":{"usedPercent":2,"windowDurationMins":300},"secondary":{"usedPercent":3,"windowDurationMins":10080}}}}}"#)!.get()
        precondition(several.map(\.usedPercent) == [1,2,3] && several.map(\.group) == [nil,"Mini","Mini"])
        func problem(_ text:String) -> Codex.Problem? { if case .failure(let p)? = codex(text) { return p }; return nil }
        precondition(problem(#"{"id":2,"error":{"code":-32600,"message":"chatgpt authentication required to read rate limits"}}"#) == .apiKey)
        precondition(problem(#"{"id":2,"result":{"rateLimits":{"primary":null,"secondary":null}}}"#) == .noLimits)
        precondition(claude.closest?.usedPercent == 86 && claude.closest?.label == "Weekly" && [Window]().closest == nil)
        let t0 = Date(timeIntervalSince1970:1_800_000_000)
        func limit(_ p:Double,_ hours:Double?) -> [Window] { [Window(usedPercent:p,windowMinutes:10080,resetsAt:hours.map { ISO8601DateFormatter().string(from:t0.addingTimeInterval($0*3600)) })] }
        func check(_ w:[Window],_ state:Alerts.State,_ hours:Double = 0) -> ([String],Alerts.State) {
            let r = Alerts.check(w,provider:"claude",title:"Claude",state:state,now:t0.addingTimeInterval(hours*3600)); return (r.notes.map(\.title),r.state)
        }
        precondition(check(limit(79,2),[:]).0.isEmpty)
        let (first,high) = check(limit(88,2),[:])
        precondition(first == ["Claude: Weekly limit at 88%"] && check(limit(91,2),high).0.isEmpty)
        precondition(check(limit(79,2),high).0.isEmpty && check(limit(88,2),high,3).0.isEmpty)
        let (renewed,clear) = check(limit(1,170),high,3)
        precondition(renewed == ["Claude: Weekly limit reset"] && clear.isEmpty && check(limit(1,170),clear,3).0.isEmpty)
        precondition(check(limit(0,nil),high).0 == ["Claude: Weekly limit reset"] && check(limit(85,170),high,3).0 == ["Claude: Weekly limit at 85%"])
        precondition(check([],high,3).0.isEmpty && check([Window(usedPercent:1,windowMinutes:300,resetsAt:nil)],high,3).0 == ["Claude: Weekly limit reset"])
        let noReset = check(limit(90,nil),[:]).1
        precondition(check(limit(92,nil),noReset).0.isEmpty && (try! JSONDecoder().decode(Alerts.State.self,from:JSONEncoder().encode(noReset))) == noReset)
        for logo in [Logo.openAI,Logo.claude,Logo.grokBot,Logo.grokBuild] {
            // Drawn pixels must be neither empty nor a solid block, which is how a broken path shows up.
            let map = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:32,pixelsHigh:32,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:map)
            logo!.draw(in:NSRect(x:0,y:0,width:32,height:32))
            let filled = (0..<1024).filter { map.colorAt(x:$0%32,y:$0/32)!.alphaComponent > 0.5 }.count
            precondition((150...900).contains(filled))
        }
        print("Quota tests passed")
    }
}
