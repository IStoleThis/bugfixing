import SwiftUI

struct GuitarFretboardView: View {
    private let strings = ["E", "A", "D", "G", "B", "e"]
    private let frets = Array(0...12)
    @State private var selectedString = 5
    @State private var selectedFret = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Tap a string and fret").font(.headline)
            HStack(spacing: 3) {
                ForEach(frets, id: \.self) { fret in
                    Text(fret == 0 ? "Open" : "\(fret)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(strings.indices.reversed(), id: \.self) { stringIndex in
                HStack(spacing: 3) {
                    Text(strings[stringIndex])
                        .font(.caption.bold())
                        .frame(width: 18)
                    ForEach(frets, id: \.self) { fret in
                        Button {
                            selectedString = stringIndex
                            selectedFret = fret
                        } label: {
                            Circle()
                                .fill(selectedString == stringIndex && selectedFret == fret ? Color.orange : Color.gray.opacity(0.35))
                                .frame(height: 22)
                                .frame(maxWidth: .infinity)
                                .overlay {
                                    if selectedString == stringIndex && selectedFret == fret {
                                        Circle().stroke(.white, lineWidth: 1.5)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(strings[stringIndex]) string, fret \(fret)")
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(selectedFret == 0 ? "Open \(strings[selectedString]) string" : "\(strings[selectedString]) string · fret \(selectedFret)")
                    .font(.title3.bold())
                Text(selectedFret == 0
                     ? "Play this string without pressing a fret."
                     : "Place a fingertip just behind fret \(selectedFret), then pluck the \(strings[selectedString]) string.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}
