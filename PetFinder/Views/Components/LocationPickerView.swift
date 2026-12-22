import SwiftUI
import MapKit

/// 拖動地圖、以中心十字選擇位置
struct LocationPickerView: View {
    var initial: Coordinate
    var onPick: (Coordinate) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(LocationManager.self) private var location
    @State private var position: MapCameraPosition
    @State private var center: Coordinate

    init(initial: Coordinate, onPick: @escaping (Coordinate) -> Void) {
        self.initial = initial
        self.onPick = onPick
        _position = State(initialValue: .region(MKCoordinateRegion(
            center: initial.clCoordinate, latitudinalMeters: 1200, longitudinalMeters: 1200
        )))
        _center = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            Map(position: $position) {
                UserAnnotation()
            }
            .onMapCameraChange(frequency: .continuous) { context in
                center = Coordinate(context.region.center)
            }
            .overlay {
                Image(systemName: "mappin")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(Theme.lostRed)
                    .offset(y: -18)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 10) {
                    Text(center.shortText)
                        .font(.footnote.monospacedDigit())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.thinMaterial, in: Capsule())
                    HStack {
                        Button {
                            withAnimation {
                                position = .region(MKCoordinateRegion(
                                    center: location.bestCoordinate.clCoordinate, latitudinalMeters: 800, longitudinalMeters: 800
                                ))
                            }
                        } label: {
                            Label("目前位置", systemImage: "location.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        Button {
                            onPick(center)
                            dismiss()
                        } label: {
                            Text("使用這個位置").bold()
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .controlSize(.large)
                }
                .padding()
            }
            .navigationTitle("選擇地點")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}
