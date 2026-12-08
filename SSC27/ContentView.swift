//
//  ContentView.swift
//  SSC27
//
//  Created by Ulisses Bonfim on 07/12/26.
//

import SwiftUI
import RealityKit

struct ContentView: View {

    var body: some View {
        VStack(spacing: 20) {
            Text("SSC27")
                .font(.largeTitle)
            
            ToggleImmersiveSpaceButton()
        }
        .padding(32)
    }
}

#Preview(windowStyle: .automatic) {
    ContentView()
        .environment(AppModel())
}
