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
    
    triangle.components.set(InputTargetComponent())
    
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
func moveStick(
    _ stick: Entity,
    to targetPosition: SIMD3<Float>,
    orientation targetOrientation: simd_quatf,
    relativeTo group: Entity
) -> Bool? {
    
    guard let triangle = group.findEntity(named: "Triangle") else { return nil }
    
    let stickBounds = stick.visualBounds(relativeTo: stick)
    
    let halfLength = stickBounds.extents.y * 0.5
    
    let stickRadius = max(
        stickBounds.extents.x,
        stickBounds.extents.z
    ) * 0.5
    
    let rodEntities = triangle.children.compactMap{
        $0 as? ModelEntity
    }
    
    let rods = rodEntities.map { rod in
        let bounds = rod.visualBounds(relativeTo: rod)
        let rodHalfLenght = bounds.extents.y * 0.5
        
        let rodRadius = max(
            bounds.extents.x,
            bounds.extents.z
        ) * 0.5
        
        let clearance = stickRadius + rodRadius + 0.0005
        
        let start = rod.convert(position: [0, -rodHalfLenght, 0], to: group)
        let end = rod.convert(position: [0, rodHalfLenght, 0], to: group)
        
        return (
            start: start,
            end: end,
            clearance: clearance
        )
    }
    
    func distances(
        at position: SIMD3<Float>,
        orientation: simd_quatf
    ) -> [Float] {
        let offset = orientation.act(
            SIMD3<Float>(0, halfLength, 0)
        )

        return rods.map { rod in
            distanceBetweenSegments(
                position - offset,
                position + offset,
                rod.start,
                rod.end
            )
        }
    }
    
    var position = stick.position(relativeTo: group)
    var orientation = stick.orientation(relativeTo: group)

    var currentDistances = distances(
        at: position,
        orientation: orientation
    )

    func allows(_ candidateDistances: [Float]) -> Bool {
        for index in rods.indices {
            let candidate = candidateDistances[index]
            let previous = currentDistances[index]
            let clearance = rods[index].clearance

            if candidate < clearance && candidate < previous {
                return false
            }
        }

        return true
    }
    
    let displacement = targetPosition - position

    let alignment = min(
        Float(1),
        abs(simd_dot(orientation.vector, targetOrientation.vector))
    )

    let angle = 2 * acos(alignment)

    guard simd_length(displacement) > 0.00001
            || angle > 0.0001 else {
        return nil
    }

    let travel = simd_length(displacement) + angle * halfLength
    let stepCount = max(1, Int(ceil(travel / 0.001)))

    let positionStep = displacement / Float(stepCount)

    let rotationStep = simd_normalize(
        simd_slerp(
            orientation,
            targetOrientation,
            1 / Float(stepCount)
        ) * orientation.inverse
    )
    
    var didHitTriangle = false

    for _ in 0..<stepCount {
        let nextPosition = position + positionStep
        let nextOrientation = simd_normalize(
            rotationStep * orientation
        )

        let candidateDistances = distances(
            at: nextPosition,
            orientation: nextOrientation
        )

        if allows(candidateDistances) {
            position = nextPosition
            orientation = nextOrientation
            currentDistances = candidateDistances
        } else {
            didHitTriangle = true

            let translationDistances = distances(
                at: nextPosition,
                orientation: orientation
            )

            if allows(translationDistances) {
                position = nextPosition
                currentDistances = translationDistances
            }

            let rotationDistances = distances(
                at: position,
                orientation: nextOrientation
            )

            if allows(rotationDistances) {
                orientation = nextOrientation
                currentDistances = rotationDistances
            }

        }
    }

    stick.setPosition(position, relativeTo: group)
    stick.setOrientation(orientation, relativeTo: group)

    return didHitTriangle
    
//    guard let scene = stick.scene,
//          let shape = stick.components[CollisionComponent.self]?.shapes.first else { return nil }
//    
//    let startPosition = stick.position(relativeTo: group)
//    let startOrientation = stick.orientation(relativeTo: group)
//    
//    let positionChanged = simd_distance(startPosition, targetPosition) > 0.00001
//    let rotationAligment = abs(
//        simd_dot(startOrientation.vector, targetOrientation.vector)
//    )
//    
//    let orientationChanged = rotationAligment < 0.999999
//    
//    guard positionChanged || orientationChanged else { return nil }
//    
//    let hit = scene.convexCast(
//        convexShape: shape,
//        fromPosition: startPosition,
//        fromOrientation: startOrientation,
//        toPosition: targetPosition,
//        toOrientation: targetOrientation,
//        query: .nearest,
//        mask: CollisionGroups.triangle,
//        relativeTo: group
//    ).first
//    
//    print(
//        "Collision check | hit:", hit?.entity.name ?? "none",
//        "| distance:", hit?.distance ?? -1,
//        "| start:", startPosition,
//        "| target:", targetPosition
//    )
//    
//    if hit != nil {
//        return true
//    }
//    
//    stick.setPosition(targetPosition, relativeTo: group)
//    stick.setOrientation(targetOrientation, relativeTo: group)
//    
//    return false
}

private func distanceFromPointToSegment(
    _ point: SIMD3<Float>,
    start: SIMD3<Float>,
    end: SIMD3<Float>
) -> Float {
    let direction = end - start
    let lenghtSquared = simd_length_squared(direction)
    
    guard lenghtSquared > 0.000000000001 else {
        return simd_distance(point, start)
    }
    
    let projection = simd_dot(
        point - start,
        direction
    ) / lenghtSquared
    
    let fraction = min(Float(1), max(Float(0), projection))
    let closestPoint = start + direction * fraction
    
    return simd_distance(point, closestPoint)
}

private func distanceBetweenSegments(
    _ firstStart: SIMD3<Float>,
    _ firstEnd: SIMD3<Float>,
    _ secondStart: SIMD3<Float>,
    _ secondEnd: SIMD3<Float>
) -> Float {
    let firstToSecond = min(
        distanceFromPointToSegment(
            firstStart, start: secondStart, end: secondEnd
        ),
        distanceFromPointToSegment(
            firstEnd, start: secondStart, end: secondEnd
        )
    )
    
    let secondToFirst = min(
        distanceFromPointToSegment(
            secondStart, start: firstStart, end: firstEnd
        ),
        distanceFromPointToSegment(
            secondEnd, start: firstStart, end: firstEnd
        )
    )
    
    let firstDirection = firstEnd - firstStart
    let secondDirection = secondEnd - secondStart
    let offset = firstStart - secondStart

    let firstLengthSquared = simd_length_squared(firstDirection)
    let secondLengthSquared = simd_length_squared(secondDirection)

    let directionsDot = simd_dot(firstDirection, secondDirection)
    let firstOffsetDot = simd_dot(firstDirection, offset)
    let secondOffsetDot = simd_dot(secondDirection, offset)

    let denominator = firstLengthSquared * secondLengthSquared
        - directionsDot * directionsDot
    
    var result = min(firstToSecond, secondToFirst)

    if denominator > 0.000000000001 {
        let firstFraction = (
            directionsDot * secondOffsetDot
            - secondLengthSquared * firstOffsetDot
        ) / denominator

        let secondFraction = (
            firstLengthSquared * secondOffsetDot
            - directionsDot * firstOffsetDot
        ) / denominator

        if (0...1).contains(firstFraction)
            && (0...1).contains(secondFraction) {
            let firstPoint = firstStart
                + firstDirection * firstFraction

            let secondPoint = secondStart
                + secondDirection * secondFraction

            result = min(
                result,
                simd_distance(firstPoint, secondPoint)
            )
        }
    }

    return result
    
}
