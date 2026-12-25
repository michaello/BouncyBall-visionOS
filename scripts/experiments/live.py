"""Compile production contact and pose calculations in a headless frame loop.

SwiftUI, entity display and analytics are replaced at their side-effect boundaries.
"""
from pathlib import Path
import re


def section(text,start,end):
    a = text.index(start)
    return text[a:text.index(end,a)]


def generate():
    vision = Path('BouncyBall/visionOS')
    def view(suffix):
        return (vision/('TableTennisExperience'+suffix+'.swift')).read_text()

    scenario = section(view('ValidationScenario'),'func runValidationNaturalHandContact','func runValidationForcedHandContact')
    for forbidden in ['mountedHandHitArmedAt','mountedHandPoseCountSinceNeutral','lastMountedHandHitTestBallPosition',
                      'mountedHandPaddleVelocity','resetSimulation(','detectMountedHandPaddleHit(']:
        if forbidden in scenario:
            raise ValueError('privileged contact '+forbidden)
    detector = section(view('HandHitDetection'),'    func detectMountedHandPaddleHit','        lastMountedHandHitTime = now')
    if 'validation' in detector.lower():
        raise ValueError('validation branch in live gate')
    detector = re.sub(r'logHandHitReject\(reason: ("\w+").*',r'rejection = \1',detector)
    if 'lastMountedHandHitTestBallPosition = nil' not in section(view('RallyUtilities'),'func resetSimulation','simulation.reset('):
        raise ValueError('sweep history survives ball reset')
    spin = section(view('HandHitDetection'),'        applyHit(', '            contactLabel: "Mounted hand"')
    delta = re.search(r'spin: (.*),',spin)[1]
    adapter = section((vision/'TableTennisMatchSimulation.swift').read_text(),'mutating func applyHandHit','func isOverTable')
    applied = re.search(r'    spin: (.*)',adapter)[1].replace('controller.', 'simulation.')
    hand = view('HandInput')
    arming = section(hand,'            mountedHandHitArmedAt = timestamp','            mountedHandHitObbHalfExtents')
    velocity = section(hand,'        let dt = max(Float(timestamp - (lastMountedHandPaddleTime','        if shouldMapMountedHandPose(pose, source: source)')
    velocity = re.sub(r'appendHandTraceEvent\(kind: "handPoseRejected".*','rejection = "jump"',velocity)
    count = section(hand,'        lastMountedHandPaddleTime = timestamp','        if !mountedHandHitArmedLogged')
    history = section(hand,'        previousMountedHandPaddlePosition = mountedHandPaddlePosition','        mountedHandPaddleFaceNormal = hitPose.faceNormal')
    constants = section((vision/'TableTennisMatchSimulation.swift').read_text(),'    static let tableLength','    enum ContactKind')
    return ('import Foundation\nimport simd\nenum TableTennisMatchSimulation {\n'+constants+'}\nextension FrameLoop {\n'+
        section(view('HitMath'),'    struct PaddleRebound','    func distanceFromPoint')+
        section(view('RallyUtilities'),'    func ballisticVelocity','\n    }')+'\n    }\n'+
        section(view('SimulatedHand'),'    func normalizedOr','\n    }')+'\n    }\n'+
        section(view('PhoneMotion'),'    func mixFloat','    func shapedControllerAxis')+
        section(view('PhoneMotion'),'    func clampVectorMagnitude','\n    }')+'\n    }\n'+
        detector.replace('    func detect','    mutating func detect')+"""
        let spin = """+delta+"""
        let appliedSpin = """+applied+"""
        precondition(length(appliedSpin - boundedHitSpin) < 0.0001, "spin applied twice")
        accept(velocity: hitVelocity, spin: appliedSpin, now: now)
    }

    mutating func updatePose(_ position: SIMD3<Float>?, at timestamp: TimeInterval) {
        guard let position else {
            handPaddleMounted = false
            mountedHandPaddlePosition = nil
            previousMountedHandPaddlePosition = nil
            previousMountedHandPaddleOrientation = nil
            lastMountedHandPaddlePosition = nil
            lastMountedHandPaddleOrientation = nil
            lastMountedHandPaddleTime = nil
            lastMountedHandHitTestBallPosition = nil
            mountedHandPoseCountSinceNeutral = 0
            mountedHandHitArmedAt = .infinity
            return
        }
        if lastMountedHandPaddleTime == nil {
"""+arming+"""
            lastMountedHandHitTime = timestamp
        }
        let hitPose = (position: position, orientation: simd_quatf(angle: -.pi/2,axis: SIMD3<Float>(0,1,0)))
"""+velocity+count+history+"""
        handPaddleMounted = true
    }
}
""")
