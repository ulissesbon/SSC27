//
//  ImmersiveView.swift
//  SSC27
//
//  Created by Ulisses Bonfim on 07/12/26.
//

import SwiftUI
import RealityKit
import simd
import ARKit

struct ImmersiveView: View {
    @Environment(AppModel.self) private var appModel
    
    private struct GrabState {
        let instrument: Entity

        let initialPosition: SIMD3<Float>
        let initialOrientation: simd_quatf

        let initialGripPosition: SIMD3<Float>
        let initialGripOrientation: simd_quatf?
    }
    
    @State private var handSession = ARKitSession()
    
    @State private var isEnvironmentReady = false
    @State private var welcomeCaption = ""
    
    @State private var narrator = ExperienceNarrator()
    @State private var hasStartedIntroduction = false
    
    @State private var playbackControllers: [AudioPlaybackController] = []
    @State private var initialStickPosition: SIMD3<Float>? = nil
    @State private var triangleSound: AudioFileResource? = nil
    @State private var isTouchingTriangle = false
    @State private var initialStickOrientation: simd_quatf? = nil
    
    @State private var initialTrianglePosition: SIMD3<Float>? = nil
    @State private var initialTriangleOrientation: simd_quatf? = nil
    @State private var stickEntity = makeStick()
    @State private var triangleEntity = makeTriangle()
    
    @State private var activeGrabs:
        [SpatialEventCollection.Event.ID: GrabState] = [:]
    @State private var seenGrabEvents:
        Set<SpatialEventCollection.Event.ID> = []
    
    private static let instrumentInvitationText =
        "Hoje, o convite é para você experimentar o triângulo."
    
    private let introductionBlocks: [String] = [
        // Welcome
        "Pode chegar.",
        "Este alpendre é um convite para um encontro de forró, aqui e agora.",

        // Cultural context
        "Com raízes no Nordeste brasileiro, o forró reúne música, dança e convivência.",
        "Quem toca, canta, dança e ensina ajuda essa cultura a continuar.",

        // Imagination and affection
        "Imagine amigos e vizinhos chegando,",
        "uma conversa virando dança, a alegria de estar junto.",
        "Saberes passam entre gerações e ganham vida em novos encontros.",

        // Instrument invitation
        "No forró pé de serra, sanfona, zabumba e triângulo",
        "formam um conjunto característico.",
        Self.instrumentInvitationText,

        // Lesson introduction
        "Já conhece esse som?",
        "Ou vai descobrir agora?",
        "Você pode começar do seu jeito.",
        "Vamos ouvir o triângulo e aprender os primeiros movimentos."
    ]
    
    var body: some View {
        RealityView { content, attachments in
            let instruments = Entity()
            content.add(instruments)
            
            let stick = stickEntity
            stick.isEnabled = false
            stick.position = [0.15, 1.5, -0.45]
            instruments.addChild(stick)

            let triangle = triangleEntity
            triangle.isEnabled = false
            triangle.position = [-0.20, 1.5, -0.45]
            instruments.addChild(triangle)
            
            triangle.components.set(SpatialAudioComponent(gain: -6))
            
            do {
                triangleSound = try await AudioFileResource(named: "triangle-hit.wav")
                print("Triangle sound loaded")
            } catch {
                print("Failed to load triangle sound: ", error)
            }
            
            do {
                let environment = try await Entity(
                    named: "ForroEnvironment",
                    in: .main
                )
                content.add(environment)
                
                guard !Task.isCancelled else { return }

                if let caption = attachments.entity(for: "welcome-caption") {
                    caption.position = [0, 1.15, -1.0]
                    content.add(caption)
                }

                isEnvironmentReady = true
            } catch {
                print("Failed to load environment:", error)
            }
        } attachments: {
            Attachment(id: "welcome-caption") {
                VStack(spacing: 16) {
                    Text(welcomeCaption)
                        .font(.title2)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .padding(20)
                        .frame(width: 560)
                        .glassBackgroundEffect()
                        .opacity(welcomeCaption.isEmpty ? 0 : 1)

                    ToggleImmersiveSpaceButton()
                }
            }
        }
        .gesture(instrumentGesture)
        .task {
            print("Hand tracking task entered.")

            await trackLeftHandPinch()

            print(
                "Hand tracking task ended. Cancelled:",
                Task.isCancelled
            )
        }
        .onChange(of: appModel.isDamped) { _, isDamped in
            print("Left-hand damping:", isDamped ? "ON" : "OFF")

            if isDamped {
                dampActiveSounds()
            }
        }
        .onChange(of: isEnvironmentReady) { _, isReady in
            guard isReady, !hasStartedIntroduction else {
                return
            }

            hasStartedIntroduction = true

            narrator.speak(introductionBlocks) { text in
                welcomeCaption = text

                if text == Self.instrumentInvitationText {
                    triangleEntity.isEnabled = true
                    stickEntity.isEnabled = true
                }
            }
        }
        .onDisappear {
            for controller in playbackControllers{
                controller.stop()
            }
            narrator.stop()
            triangleEntity.isEnabled = false
            stickEntity.isEnabled = false
            hasStartedIntroduction = false
            welcomeCaption = ""
            isEnvironmentReady = false
            activeGrabs.removeAll()
            seenGrabEvents.removeAll()
            
            playbackControllers.removeAll()
            initialStickPosition = nil
            initialStickOrientation = nil
            isTouchingTriangle = false
            initialTrianglePosition = nil
            initialTriangleOrientation = nil
            
            handSession.stop()
            appModel.isDamped = false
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
    
    private func trackLeftHandPinch() async {
        guard HandTrackingProvider.isSupported else {
            print("Hand tracking is unavailable.")
            return
        }

        let handTracking = HandTrackingProvider()

        do {
            print("Starting hand tracking session...")

            try await handSession.run([handTracking])
            print("Hand tracking started.")
            
            for await update in handTracking.anchorUpdates {
                guard !Task.isCancelled else { break }

                let hand = update.anchor
                guard hand.chirality == .left else { continue }

                guard update.event != .removed,
                      hand.isTracked,
                      let skeleton = hand.handSkeleton else {
                    appModel.isDamped = false
                    continue
                }

                let thumb = skeleton.joint(.thumbTip)
                let index = skeleton.joint(.indexFingerTip)

                guard thumb.isTracked, index.isTracked else {
                    appModel.isDamped = false
                    continue
                }

                let thumbPosition = thumb.anchorFromJointTransform.columns.3
                let indexPosition = index.anchorFromJointTransform.columns.3

                let distance = simd_distance(thumbPosition, indexPosition)

                let threshold: Float = appModel.isDamped ? 0.03 : 0.02
                appModel.isDamped = distance < threshold
            }

            appModel.isDamped = false
            
        } catch {
            print("Failed to start hand tracking:", error)
        }
    }
    
    private var instrumentGesture: some Gesture {
        SpatialEventGesture()
            .targetedToAnyEntity()
            .onChanged { value in
                for event in value.gestureValue {
                    switch event.phase {
                    case .active:
                        if seenGrabEvents.insert(event.id).inserted {
                            beginGrab(for: event, value: value)
                        }

                        updateGrab(for: event, value: value)

                    case .ended, .cancelled:
                        if let grab = activeGrabs.removeValue(
                            forKey: event.id
                        ), grab.instrument === stickEntity {
                            isTouchingTriangle = false
                        }

                        seenGrabEvents.remove(event.id)

                    @unknown default:
                        break
                    }
                }
            }
            .onEnded { _ in
                activeGrabs.removeAll()
                seenGrabEvents.removeAll()
                isTouchingTriangle = false
            }
    }
    
    private func beginGrab(
        for event: SpatialEventCollection.Event,
        value: EntityTargetValue<SpatialEventCollection>
    ) {
        guard event.phase == .active,
              event.kind == .directPinch,
              event.chirality == .right,
              activeGrabs[event.id] == nil,
              let target = event.targetedEntity,
              let instrument = instrumentRoot(for: target),
              instrument === stickEntity,
              let group = instrument.parent else {
            return
        }
        guard !activeGrabs.values.contains(where: {
            $0.instrument === instrument
        }) else {
            return
        }

        let gripPosition = value.convert(
            event.location3D,
            from: .local,
            to: group
        )

        let gripOrientation: simd_quatf? =
            event.inputDevicePose.map { pose in
                value.convert(
                    pose.pose3D.rotation,
                    from: .local,
                    to: group
                )
            }

        activeGrabs[event.id] = GrabState(
            instrument: instrument,
            initialPosition: instrument.position(relativeTo: group),
            initialOrientation: instrument.orientation(relativeTo: group),
            initialGripPosition: gripPosition,
            initialGripOrientation: gripOrientation
        )
    }
    
    private func updateGrab(
        for event: SpatialEventCollection.Event,
        value: EntityTargetValue<SpatialEventCollection>
    ) {
        guard event.phase == .active,
              let grab = activeGrabs[event.id],
              let group = grab.instrument.parent else {
            return
        }

        let currentGripPosition = value.convert(
            event.location3D,
            from: .local,
            to: group
        )

        var rotationDelta = simd_quatf(angle: 0, axis: [0, 1, 0])

        if let initialRotation = grab.initialGripOrientation,
           let currentPose = event.inputDevicePose {
            let currentRotation = value.convert(
                currentPose.pose3D.rotation,
                from: .local,
                to: group
            )

            rotationDelta = simd_normalize(
                currentRotation * initialRotation.inverse
            )
        }

        let gripOffset = grab.initialPosition - grab.initialGripPosition

        let targetPosition =
            currentGripPosition + rotationDelta.act(gripOffset)

        let targetOrientation = simd_normalize(
            rotationDelta * grab.initialOrientation
        )

        guard let didHit = moveInstrument(
            grab.instrument,
            to: targetPosition,
            orientation: targetOrientation,
            relativeTo: group
        ) else {
            return
        }

        if didHit && !isTouchingTriangle,
           let triangleSound {
            playTriangleSound(
                on: triangleEntity,
                resource: triangleSound
            )
        }

        isTouchingTriangle = didHit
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
