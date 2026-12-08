//
//  ImmersiveView.swift
//  SSC27
//
//  Created by Ulisses Bonfim on 07/12/26.
//

import SwiftUI
import RealityKit

struct ImmersiveView: View {
    @Environment(AppModel.self) private var appModel
    
    @State private var playbackControllers: [AudioPlaybackController] = []
    @State private var initialStickPosition: SIMD3<Float>? = nil
    @State private var triangleSound: AudioFileResource? = nil
    @State private var isTouchingTriangle = false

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
            
            triangle.components.set(SpatialAudioComponent(gain: -6))
            
            do {
                triangleSound = try await AudioFileResource(named: "triangle-hit.wav")
                print("Triangle sound loaded")
            } catch {
                print("Failed to load triangle sound: ", error)
            }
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
                    
                    guard let didHitTriangle = moveStick(
                        value.entity,
                        to: targetPosition,
                        relativeTo: group
                    ) else { return }
                    
                    if didHitTriangle && !isTouchingTriangle,
                       let triangleSound,
                       let triangle = group.findEntity(named: "Triangle") {
                        playTriangleSound(on: triangle, resource: triangleSound)
                    }
                    isTouchingTriangle = didHitTriangle
                }
                .onEnded{ _ in
                    initialStickPosition = nil
                    isTouchingTriangle = false
                }
        )
        .onChange(of: appModel.isDamped) { _, isDamped in
            if isDamped {
                dampActiveSounds()
            }
        }
        .onDisappear {
            for controller in playbackControllers{
                controller.stop()
            }
            
            playbackControllers.removeAll()
            initialStickPosition = nil
            isTouchingTriangle = false
        }
    }
    
    private func playTriangleSound(
        on triangle: Entity,
        resource: AudioFileResource
    ) {
        playbackControllers.removeAll { !$0.isPlaying }
        
        let controller = triangle.playAudio(resource)
        playbackControllers.append(controller)
        
        if appModel.isDamped {
            controller.fade(to: -.infinity, duration: 0.12)
        }
    }
    
    private func dampActiveSounds() {
        for controller in playbackControllers where controller.isPlaying {
            controller.fade(to: -.infinity, duration: 0.06)
        }
    }
}

#Preview(immersionStyle: .mixed) {
    ImmersiveView()
        .environment(AppModel())
}
