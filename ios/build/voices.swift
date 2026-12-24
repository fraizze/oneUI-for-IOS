// SPDX-License-Identifier: GPL-2.0-or-later
//
// Asks iOS for its voices in the Simulator, as Andarium does at a person's start, and whether the phone vibrates
// meanwhile, as it does next. A Mac without sound may never answer the first question, and the second may then wait
// for it: app-tests.py leaves out the tests that need the voices where this program does not end.
import AVFoundation
import CoreHaptics
import Foundation

let began = ContinuousClock.now

func say(_ text: String) {
    print("\(began.duration(to: .now)): \(text)")
    fflush(stdout)
}

say(ProcessInfo.processInfo.operatingSystemVersionString)
say("vibrates: \(CHHapticEngine.capabilitiesForHardware().supportsHaptics)")
let answered = DispatchSemaphore(value: 0)
Thread.detachNewThread {
    let voices = AVSpeechSynthesisVoice.speechVoices()
    say("voices: \(voices.count), \(Set(voices.map(\.language)).count) languages")
    answered.signal()
}
Thread.sleep(forTimeInterval: 1)
say("vibrates, asked while the voices are listed: \(CHHapticEngine.capabilitiesForHardware().supportsHaptics)")
answered.wait()
