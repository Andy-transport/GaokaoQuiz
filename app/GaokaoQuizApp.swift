import SwiftUI

@main
struct GaokaoQuizApp: App {
    @StateObject private var store = Store()
    var body: some Scene {
        WindowGroup {
            // 系统原生 TabView / NavigationStack（底栏系统原生液态玻璃）；
            // 卡片/胶囊/按钮用系统原生单层液态玻璃（Glass.swift），不手搭双层。
            TabView {
                NavigationStack { HomeView() }
                    .tabItem { Label("首页", systemImage: "house") }
                NavigationStack { PracticeView() }
                    .tabItem { Label("刷题", systemImage: "pencil.and.list.clipboard") }
                NavigationStack { ComposeHomeView() }
                    .tabItem { Label("组卷", systemImage: "doc.on.doc") }
                NavigationStack { KnowledgeHomeView() }
                    .tabItem { Label("知识点", systemImage: "list.bullet.indent") }
                NavigationStack { FormulaPracticeHomeView() }
                    .tabItem { Label("公式与基础", systemImage: "function") }
                NavigationStack { MineView() }
                    .tabItem { Label("我的", systemImage: "person.crop.circle") }
            }
            .environmentObject(store)
        }
    }
}
