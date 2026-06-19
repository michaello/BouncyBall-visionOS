//
//  ContentView.swift
//  BouncyBall
//
//  Created by Mike Pyrka on 08.07.2025.
//

import SwiftUI

// Platform router - automatically selects the right view based on platform
struct ContentView: View {
    @State private var appModel = AppModel()
    
    var body: some View {
        #if os(visionOS)
        ContentView_visionOS()
            .environment(appModel)
        #else
        ContentView_iOS()
            .environment(appModel)
        #endif
    }
}

#if os(visionOS)
#Preview(windowStyle: .automatic) {
    ContentView()
        .environment(AppModel())
}
#else
#Preview {
    ContentView()
        .environment(AppModel())
}
#endif