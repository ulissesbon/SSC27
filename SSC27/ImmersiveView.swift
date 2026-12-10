//
//  ImmersiveView.swift
//  SSC27
//
//  Created by Ulisses Bonfim on 07/12/26.
//

import SwiftUI
import RealityKit
import simd

struct ImmersiveView: View {
    @Environment(AppModel.self) private var appModel
    
    private struct GrabState {
        let instrument: Entity

        let initialPosition: SIMD3<Float>
        let initialOrientation: simd_quatf

        let initialGripPosition: SIMD3<Float>
        let initialGripOrientation: simd_quatf?
    }
    
    @State private var playbackControllers: [AudioPlaybackController] = []
    @State private var initialStickPosition: SIMD3<Float>? = nil
    @State private var triangleSound: AudioFileResource? = nil
    @State private var isTouchingTriangle = false
    @State private var initialStickOrientation: simd_quatf? = nil
    
    @State private var initialTrianglePosition: SIMD3<Float>? = nil
    @State private var initialTriangleOrientation: simd_quatf? = nil
    @State private var triangleEntity = makeTriangle()
    
    @State private var activeGrabs:
        [SpatialEventCollection.Event.ID: GrabState] = [:]
    
    var body: some View {
        RealityView { content in
            let instruments = Entity()
            content.add(instruments)
            
            let stick = makeStick()
            stick.position = [0.15, 1.2, -0.35]
            instruments.addChild(stick)
            
            let triangle = triangleEntity
            triangle.position = [-0.15, 1.2, -0.35]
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
            DragGesture(minimumDistance: 0)
                .targetedToAnyEntity()
                .onChanged { value in
                    guard value.entity.name == "Stick",
                          let group = value.entity.parent else { return }
                    
                    let initialPosition = initialStickPosition ?? value.entity.position(relativeTo: group)
                    
                    let initialOrientation = initialStickOrientation ?? value.entity.orientation(relativeTo: group)
                    
                    initialStickPosition = initialPosition
                    initialStickOrientation = initialOrientation
                    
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
                    
                    var rotationDelta = simd_quatf(angle: 0, axis: [0, 1, 0])
                    
                    if let startoPose = value.startInputDevicePose3D,
                       let currentPose = value.inputDevicePose3D {
                        let startRotation = value.convert(
                            startoPose.rotation,
                            from: .local,
                            to: group
                        )
                        
                        let currentRotation = value.convert(
                            currentPose.rotation,
                            from: .local,
                            to: group
                        )
                        
                        rotationDelta = simd_normalize(currentRotation * startRotation.inverse)
                    }
                    
                    let gripOffset = initialPosition - gestureStart
                    
                    let targetPosition = gestureCurrent + rotationDelta.act(gripOffset)
                    
                    let targetOrientation = simd_normalize(rotationDelta * initialOrientation)
                    
                    guard let didHitTriangle = moveStick(
                        value.entity,
                        to: targetPosition,
                        orientation: targetOrientation,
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
                    initialStickOrientation = nil
                    isTouchingTriangle = false
                }
        )
        .simultaneousGesture(triangleDragGesture)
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
            initialStickOrientation = nil
            isTouchingTriangle = false
            initialTrianglePosition = nil
            initialTriangleOrientation = nil
        }
    }
    
    private var triangleDragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .targetedToEntity(triangleEntity)
            .onChanged { value in
                guard let triangle = instrumentRoot(for: value.entity),
                      triangle.name == "Triangle",
                      let group = triangle.parent else {
                    return
                }
                
                let initialPosition = initialTrianglePosition
                ?? triangle.position(relativeTo: group)
                
                initialTrianglePosition = initialPosition
                
                let initialOrientation = initialTriangleOrientation
                    ?? triangle.orientation(relativeTo: group)

                initialTriangleOrientation = initialOrientation
                
                let start = value.convert(
                    value.startLocation3D,
                    from: .local,
                    to: group
                )
                
                let current = value.convert(
                    value.location3D,
                    from: .local,
                    to: group
                )
                
                var rotationDelta = simd_quatf(angle: 0, axis: [0, 1, 0])

                if let startPose = value.startInputDevicePose3D,
                   let currentPose = value.inputDevicePose3D {
                    let startRotation = value.convert(
                        startPose.rotation,
                        from: .local,
                        to: group
                    )

                    let currentRotation = value.convert(
                        currentPose.rotation,
                        from: .local,
                        to: group
                    )

                    rotationDelta = simd_normalize(
                        currentRotation * startRotation.inverse
                    )
                }

                let gripOffset = initialPosition - start
                let targetPosition = current + rotationDelta.act(gripOffset)
                let targetOrientation = simd_normalize(
                    rotationDelta * initialOrientation
                )

                triangle.setPosition(targetPosition, relativeTo: group)
                triangle.setOrientation(targetOrientation, relativeTo: group)
            }
            .onEnded { _ in
                initialTrianglePosition = nil
                initialTriangleOrientation = nil
            }
    }
    
    private func instrumentRoot(for entity: Entity) -> Entity? {
        var candidate: Entity? = entity
        
        while let current = candidate {
            if current.name == "Stick"
                || current.name == "Triangle" {
                return current
            }
            
            candidate = current.parent
        }
        
        return nil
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
