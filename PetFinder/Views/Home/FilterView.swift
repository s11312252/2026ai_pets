import SwiftUI

/// 二階段篩選：第一階段（地區 / 類別 / 時間），第二階段下滑展開（項圈 / 毛色 / 特殊標記）
/// 按「確認查詢」後，首頁列表、地圖與路人拍的全部即時連動
struct FilterView: View {
    var onApply: (() -> Void)?

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft = SearchFilter()
    @State private var showAllCities = false
    @State private var showStageTwo = false

    var body: some View {
        NavigationStack {
            Form {
                Section("地區") {
                    FlowLayout {
                        ForEach(showAllCities ? Taiwan.cities : Taiwan.featuredCities, id: \.self) { city in
                            ChipButton(title: city, isSelected: draft.cities.contains(city)) {
                                draft.cities.formSymmetricDifference([city])
                            }
                        }
                        Button(showAllCities ? "收合" : "展開 ›") {
                            withAnimation { showAllCities.toggle() }
                        }
                        .font(.subheadline)
                        .padding(.vertical, 7)
                    }
                    .padding(.vertical, 4)
                }

                Section("寵物類別") {
                    FlowLayout {
                        ForEach(Species.allCases) { species in
                            ChipButton(title: species.rawValue, isSelected: draft.species.contains(species)) {
                                draft.species.formSymmetricDifference([species])
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("走失 / 目擊時間") {
                    Picker("時間", selection: $draft.timeWindow) {
                        ForEach(TimeWindow.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    DisclosureGroup(isExpanded: $showStageTwo.animation()) {
                        Picker("項圈", selection: $draft.collar) {
                            Text("不限").tag(CollarStatus?.none)
                            ForEach(CollarStatus.allCases) { Text($0.rawValue).tag(CollarStatus?.some($0)) }
                        }
                        .pickerStyle(.segmented)
                        .padding(.vertical, 4)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("毛色").font(.subheadline).foregroundStyle(.secondary)
                            FurColorPicker(selection: $draft.colors)
                        }
                        .padding(.vertical, 4)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("特殊標記").font(.subheadline).foregroundStyle(.secondary)
                            SpecialMarkPicker(selection: $draft.marks)
                        }
                        .padding(.vertical, 4)
                        TextField("其他關鍵字（例如：鈴鐺、黃眼）", text: $draft.keyword)
                    } label: {
                        Label("深度特徵（第二階段）", systemImage: "slider.horizontal.3")
                            .font(.headline)
                    }
                }
            }
            .navigationTitle("輸入資訊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("重設") { draft = SearchFilter() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("關閉") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    store.filter = draft
                    dismiss()
                    onApply?()
                } label: {
                    Text("確認查詢").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding()
                .background(.bar)
            }
            .onAppear {
                draft = store.filter
                showStageTwo = draft.collar != nil || !draft.colors.isEmpty || !draft.marks.isEmpty
                showAllCities = !draft.cities.isSubset(of: Set(Taiwan.featuredCities))
            }
        }
    }
}
