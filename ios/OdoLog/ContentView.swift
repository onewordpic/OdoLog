import SwiftUI

struct ContentView: View {
    @State private var isLoading = true
    @State private var canGoBack = false

    var body: some View {
        ZStack(alignment: .top) {
            WebView(
                url: AppConfig.startURL,
                isLoading: $isLoading,
                canGoBack: $canGoBack
            )
            .ignoresSafeArea(.container, edges: .bottom)

            if isLoading {
                ProgressView()
                    .tint(.white)
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(Color(red: 0.11, green: 0.10, blue: 0.09).opacity(0.92))
            }
        }
        .background(Color(red: 0.11, green: 0.10, blue: 0.09))
    }
}

#Preview {
    ContentView()
}
