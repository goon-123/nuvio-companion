import CompanionKit
import SwiftUI
import WebKit

/// Plays a title's trailers without leaving the app.
struct TrailerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(TVModel.self) private var tv
    @Environment(\.dismiss) private var dismiss
    let title: Title
    @State var trailers: [Trailer]
    @State private var playing: Trailer?
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let playing {
                        YouTubePlayer(id: playing.youtube).aspectRatio(16 / 9, contentMode: .fit).id(playing.youtube)
                        HStack {
                            Text(title.name).font(.wide(.title3)).foregroundStyle(Color.ink)
                            Spacer()
                            Link("Open in YouTube", destination: URL(string: playing.link)!).font(.footnote.weight(.semibold))
                        }
                        .padding(.horizontal)
                        HStack(spacing: 10) {
                            Button {
                                tv.playTrailer(of: title)
                                dismiss()
                            } label: { Label("Nuvio on TV", systemImage: "tv").frame(maxWidth: .infinity) }
                                .buttonStyle(BigButton())
                                .disabled(title.nuvioID == nil)
                            Button {
                                tv.playInYouTube(playing, of: title)
                                dismiss()
                            } label: { Label("YouTube on TV", systemImage: "play.rectangle").frame(maxWidth: .infinity) }
                                .buttonStyle(BigButton(isMain: false))
                        }
                        .padding(.horizontal)
                        if trailers.count > 1 { others }
                    } else if isLoading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 120)
                    } else {
                        ContentUnavailableView("No trailer yet", systemImage: "film", description: Text("Simkl doesn't have one for \(title.name)."))
                    }
                }
            }
            .background(Color.page)
            .navigationTitle("Trailer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .task {
                if trailers.isEmpty { trailers = await model.trailers(of: title) }
                playing = trailers.first
                isLoading = false
            }
        }
    }

    private var others: some View {
        VStack(spacing: 0) {
            ForEach(trailers) { trailer in
                Hairline()
                Button { playing = trailer } label: {
                    HStack(spacing: 12) {
                        WebImage(url: URL(string: "https://i.ytimg.com/vi/\(trailer.youtube)/mqdefault.jpg")).frame(width: 112, height: 63).clipShape(.rect(cornerRadius: 9))
                        Text(trailer.name).font(.subheadline.weight(.medium)).foregroundStyle(trailer == playing ? Color.amber : Color.ink).lineLimit(2).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 8).contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal)
    }
}

/// YouTube's own player. It only plays when it's told which app it's in, which is what the page's address is for.
private struct YouTubePlayer: UIViewRepresentable {
    let id: String

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.isScrollEnabled = false
        let origin = "https://com.nuviocompanion.ios"
        view.loadHTMLString("""
        <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body{margin:0;height:100%;background:#000}iframe{border:0;width:100%;height:100%}</style>
        <iframe src="https://www.youtube.com/embed/\(id)?playsinline=1&autoplay=1&rel=0&origin=\(origin)" referrerpolicy="strict-origin-when-cross-origin" allow="autoplay; encrypted-media; fullscreen; picture-in-picture" allowfullscreen></iframe>
        """, baseURL: URL(string: origin))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}
    static func dismantleUIView(_ view: WKWebView, coordinator: ()) { view.loadHTMLString("", baseURL: nil) }
}
