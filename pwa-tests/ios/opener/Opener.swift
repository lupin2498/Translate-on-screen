// Ứng dụng thử: mở Safari bằng UIApplication.open với link dài, để biết iOS có cắt link không.
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = UIViewController()
        window?.makeKeyAndVisible()
        let env = ProcessInfo.processInfo.environment
        let n = Int(env["LINK_CHARS"] ?? "") ?? 1000
        // LINK_FILE: mở đúng link ghi trong tệp (mang ảnh thật) thay cho link dài giả
        let real = env["LINK_FILE"].flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
        let link = real ?? "http://localhost:8123/?app=\(n)#" + String(repeating: "B", count: n)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let url = URL(string: link)!
            application.open(url) { ok in
                let note = URL(string: "http://localhost:8123/__report")!
                var r = URLRequest(url: note)
                r.httpMethod = "POST"
                r.httpBody = Data("{\"test\":\"app-open\",\"n\":\(link.count),\"ok\":\(ok)}".utf8)
                URLSession.shared.dataTask(with: r).resume()
            }
        }
        return true
    }
}
