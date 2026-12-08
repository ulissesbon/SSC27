//
//  InstrumentEntities.swift.swift
//  SSC27
//
//  Created by Ulisses Bonfim on 08/12/26.
//

import SwiftUI
import RealityKit
import simd

private enum CollisionGroups {
    static let stick = CollisionGroup(rawValue: 1 << 0)
    static let triangle = CollisionGroup(rawValue: 1 << 1)
}

@MainActor
func makeStick() -> ModelEntity {
    let mesh = MeshResource.generateCylinder(
        height: 0.25,
        radius: 0.01
    )
    
    let material = SimpleMaterial(
        color: .red,
        roughness: 0.8,
        isMetallic: false
    )
    
    let stick = ModelEntity(
        mesh: mesh,
        materials: [material]
    )
    
    stick.name = "Stick"
    
    stick.generateCollisionShapes(recursive: false)
    stick.collision?.filter = CollisionFilter(group: CollisionGroups.stick, mask: CollisionGroups.triangle)
    
    stick.components.set(InputTargetComponent())
    
    return stick
}

@MainActor
func makeTriangle() -> Entity {
    let triangle = Entity()
    triangle.name = "Triangle"
    
    let material = SimpleMaterial(
        color: .yellow,
        roughness: 0.6,
        isMetallic: false
    )
    
    func makeRod(
        name: String,
        length: Float,
        position: SIMD3<Float>,
        angle: Float
    ) -> ModelEntity {
        let rod = ModelEntity(
            mesh: .generateCylinder(
                height: length,
                radius: 0.006
            ),
            materials: [material]
        )
        
        rod.name = name
        rod.position = position
        rod.orientation = simd_quatf(
            angle: angle,
            axis: [0, 0, 1]
        )
        
        // Give each rod its own collision shape.
        rod.generateCollisionShapes(recursive: false)
        rod.collision?.filter = CollisionFilter(
            group: CollisionGroups.triangle,
            mask: CollisionGroups.stick
        )
        
        return rod
    }
    
    let leftRod = makeRod(
        name: "LeftRod",
        length: 0.25,
        position: [-0.0625, 0, 0],
        angle: -.pi / 6
    )
    
    let rightRod = makeRod(
        name: "RightRod",
        length: 0.25,
        position: [0.0625, 0, 0],
        angle: .pi / 6
    )
    
    // Shorten the base to leave an opening on the right.
    let baseRod = makeRod(
        name: "BaseRod",
        length: 0.23,
        position: [-0.01, -0.10825, 0],
        angle: .pi / 2
    )
    
    triangle.addChild(leftRod)
    triangle.addChild(rightRod)
    triangle.addChild(baseRod)
    
    return triangle
}

@MainActor
func moveStick(_ stick: Entity, to targetPosition: SIMD3<Float>, relativeTo group: Entity){
    guard let scene = stick.scene,
          let shape = stick.components[CollisionComponent.self]?.shapes.first else { return }
    
    let startPosition = stick.position(relativeTo: group)
    let offset = targetPosition - startPosition
    let distance = simd_length(offset)
    
    guard distance > 0.00001 else { return }
    
    let orientation = stick.orientation(relativeTo: group)
    
    let hit = scene.convexCast(
        convexShape: shape,
        fromPosition: startPosition,
        fromOrientation: orientation,
        toPosition: targetPosition,
        toOrientation: orientation,
        query: .nearest,
        mask: CollisionGroups.triangle,
        relativeTo: group
    ).first
    
    print(
        "Collision check | hit:", hit?.entity.name ?? "none",
        "| distance:", hit?.distance ?? -1,
        "| start:", startPosition,
        "| target:", targetPosition
    )
    
    if let hit {
        print("Movement blocked by:", hit.entity.name)
        return
    }

    stick.setPosition(targetPosition, relativeTo: group)
}
