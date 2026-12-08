//
//  ContentView.swift
//  SSC27
//
//  Created by Ulisses Bonfim on 07/12/26.
//

import SwiftUI
import RealityKit

struct ContentView: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        VStack(spacing: 20) {
            Text("SSC27")
                .font(.largeTitle)
            
            ToggleImmersiveSpaceButton()
            
            Button {
                appModel.isDamped.toggle()
            } label: {
                Text(appModel.isDamped ? "Release triangle" : "Damp triangle")
            }
            .disabled(appModel.immersiveSpaceState != .open)
        }
        .padding(32)
    }
}

#Preview(windowStyle: .automatic) {
    ContentView()
        .environment(AppModel())
}
