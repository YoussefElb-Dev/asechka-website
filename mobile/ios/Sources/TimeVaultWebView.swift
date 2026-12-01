import SwiftUI
import WebKit

struct TimeVaultWebView:View {
    @EnvironmentObject private var universe:UniverseStore
    @Environment(\.dismiss) private var dismiss
    @State private var retrying=false
    private var ready:Bool { universe.online && universe.browserCookie() != nil }
    var body:some View{
        NavigationStack{
            Group{
                if ready {
                    VaultBrowser(universe:universe).ignoresSafeArea(edges:.bottom)
                } else {
                    VStack(spacing:16){
                        Spacer()
                        Image(systemName:universe.online ? "lock.shield":"wifi.slash")
                            .font(.system(size:36))
                            .foregroundColor(Palette.purple)
                            .frame(width:68,height:68)
                            .background(Palette.lavender,in:Circle())
                        Text(universe.online ? "Reconnect to open our Time Vault":"Our Time Vault needs internet")
                            .font(.custom("Manrope-Bold",size:22))
                            .multilineTextAlignment(.center)
                        Text(universe.online ? "Your sealed capsules stay private on the server. Reconnect with our code in Settings or Connection to open them." : "Sealed photos and notes aren’t stored offline. Connect to the internet and try again.")
                            .font(.subheadline)
                            .foregroundColor(Palette.muted)
                            .multilineTextAlignment(.center)
                        Button{
                            Touch.tap()
                            retrying=true
                            Task{await universe.forceRefresh();retrying=false}
                        }label:{
                            HStack(spacing:8){
                                if retrying{ProgressView().tint(.white)}
                                Text(retrying ? "Checking connection…":"Try again")
                            }.frame(maxWidth:.infinity).primary()
                        }.disabled(retrying).padding(.top,6)
                        Spacer()
                    }
                    .padding(28)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .background(Palette.background)
                }
            }
            .navigationTitle("Our time vault")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar{ToolbarItem(placement:.confirmationAction){Button("Done"){dismiss()}}}
        }
        .onDisappear{Task{await universe.refreshVaultBadge()}}
    }
}
struct VaultBrowser:UIViewRepresentable {
    let universe:UniverseStore
    func makeCoordinator()->Coordinator{Coordinator()}
    func makeUIView(context:Context)->WKWebView{
        let config=WKWebViewConfiguration();config.websiteDataStore = .nonPersistent();config.allowsInlineMediaPlayback=true
        let actor=universe.actor=="asnat" ? "asnat":"youssef"
        config.userContentController.addUserScript(WKUserScript(source:"window.AsechkaActor='\(actor)';",injectionTime:.atDocumentStart,forMainFrameOnly:true))
        let web=WKWebView(frame:.zero,configuration:config);web.navigationDelegate=context.coordinator;web.uiDelegate=context.coordinator;web.isOpaque=false;web.backgroundColor=UIColor(Palette.background)
        Task{@MainActor in if let cookie=universe.browserCookie(){await config.websiteDataStore.httpCookieStore.setCookie(cookie)};web.load(URLRequest(url:URL(string:UniverseStore.site+"/vault.html")!))}
        return web
    }
    func updateUIView(_ web:WKWebView,context:Context){}
    static func dismantleUIView(_ web:WKWebView,coordinator:Coordinator){web.evaluateJavaScript("window.dispatchEvent(new Event('pagehide'))");web.stopLoading();web.configuration.websiteDataStore.httpCookieStore.getAllCookies{cookies in for cookie in cookies{web.configuration.websiteDataStore.httpCookieStore.delete(cookie)}}}
    final class Coordinator:NSObject,WKNavigationDelegate,WKUIDelegate {
        func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void){guard let url=action.request.url else{decisionHandler(.cancel);return};decisionHandler(url.scheme=="https"&&url.host=="asechka-website.youssef-elboraei-2010.workers.dev" ? .allow:.cancel)}
        func webView(_ webView:WKWebView,requestMediaCapturePermissionFor origin:WKSecurityOrigin,initiatedByFrame frame:WKFrameInfo,type:WKMediaCaptureType,decisionHandler:@escaping(WKPermissionDecision)->Void){decisionHandler(origin.host=="asechka-website.youssef-elboraei-2010.workers.dev"&&type == .camera ? .prompt:.deny)}
    }
}
