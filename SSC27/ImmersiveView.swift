//
//  ImmersiveView.swift
//  SSC27
//
//  Created by Ulisses Bonfim on 07/12/26.
//

import SwiftUI
import RealityKit

struct ImmersiveView: View {
    @State private var initialStickPosition: SIMD3<Float>? = nil

    var body: some View {
        RealityView { content in
            let instruments = Entity()
            content.add(instruments)
            
            let stick = makeStick()
            stick.position = [0.15, 1.2, -0.6]
            instruments.addChild(stick)
            
            let triangle = makeTriangle()
            triangle.position = [-0.15, 1.2, -0.6]
            instruments.addChild(triangle)
        }
        .gesture(
            DragGesture()
                .targetedToAnyEntity()
                .onChanged { value in
                    guard value.entity.name == "Stick",
                          let group = value.entity.parent else { return }
                    
                    let initialPosition = initialStickPosition ?? value.entity.position
                    
                    initialStickPosition = initialPosition
                    
                    let gestureStart = value.convert(
                        value.startLocation3D,
                        from: .local,
                        to: group
                    )
                    
                    let gestureCurrent = value.convert(
                        value.location3D,
                        from: .local,
                        to: group
                    )
                    
                    let offset = gestureCurrent - gestureStart
                    let targetPosition = initialPosition + offset
                    
                    moveStick(
                        value.entity,
                        to: targetPosition,
                        relativeTo: group
                    )
                }
                .onEnded{ _ in
                    initialStickPosition = nil
                }
        )
    }
}

#Preview(immersionStyle: .mixed) {
    ImmersiveView()
        .environment(AppModel())
}
