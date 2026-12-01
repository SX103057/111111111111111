import SwiftUI

struct ContentView: View {
    @State private var searchText = ""

    var body: some View {
        TabView {
            NavigationStack {
                VStack(spacing: 18) {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)

                        TextField("搜索创意工坊内容", text: $searchText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.search)

                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityLabel("清除搜索内容")
                        }
                    }
                    .padding(12)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))

                    Spacer()

                    Image(systemName: "shippingbox")
                        .font(.system(size: 42))
                        .foregroundStyle(.secondary)

                    Text("数据源尚未接入")
                        .font(.headline)

                    Text("完成接口核实和接入后，才会在这里显示真实的搜索结果。当前版本不会伪造结果，也不会向未经确认的地址发送请求。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 360)

                    Spacer()
                }
                .padding()
                .navigationTitle("工坊下载")
            }
            .tabItem {
                Label("发现", systemImage: "safari")
            }

            NavigationStack {
                ContentPlaceholder(
                    symbol: "arrow.down.circle",
                    title: "暂无下载任务",
                    message: "后续版本会在这里显示下载进度、状态和本地文件。"
                )
                .navigationTitle("下载")
            }
            .tabItem {
                Label("下载", systemImage: "arrow.down.circle")
            }

            NavigationStack {
                List {
                    Section("数据源") {
                        LabeledContent("补给站", value: "待核实接入")
                        LabeledContent("Steam 公共内容", value: "尚未实现")
                    }

                    Section("应用") {
                        LabeledContent("版本", value: "0.1.0")
                        LabeledContent("最低系统", value: "iOS 16.0")
                    }
                }
                .navigationTitle("设置")
            }
            .tabItem {
                Label("设置", systemImage: "gearshape")
            }
        }
    }
}

private struct ContentPlaceholder: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: symbol)
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            Spacer()
        }
        .padding()
    }
}
