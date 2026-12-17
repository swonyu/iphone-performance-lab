# iPhone Performance Lab

Run four small Metal workloads, observe a change in battery charge or inspect the latest MetricKit reports for the sample app. All three tools run locally. The interface supports English and Arabic.

A buffer copy can pass even when **GPU command time** says **Unavailable**. The [Metal runner](Sources/PerformanceCore/GPUCounterReader.swift) checks output and work counts separately from timing. The [timing tests](Tests/PerformanceCoreTests/PerformanceCoreTests.swift) simulate a 250 ms wait with no usable GPU timestamps.

## Quick start

Open [PerformanceLab.xcodeproj](PerformanceLab.xcodeproj) in Xcode. Choose the **PerformanceLab** scheme, an iPhone simulator with iOS 17 or later and **Product → Run**. The project uses Swift 6 and Apple frameworks with no external packages.

On the **Metal** tab, tap **Run four checks**. Look for **All four checks passed** and the counts below. A failed check leaves the results empty. The button is disabled while a run is active or thermal pressure is outside nominal or fair.

If Metal is unavailable on your simulator, use the [macOS tests](#tests) or select an iPhone you control. For a personal device, configure your own development team and unique bundle identifier in Xcode.

## Reading a sample

The app generates inputs and checks the [shaders](Shaders/GPUCounterInstrumentation.metal) against [CPU references and expected counts](Sources/PerformanceCore/ProbeMetrics.swift).

- The **buffer copy** checks all 65,539 floats, including the last partial threadgroup.
- The **matrix multiply** checks 391 values from multiplying a 17 × 16 matrix by a 16 × 23 matrix.
- The **dense layer** checks 49 outputs from 32 inputs with bias and GELU activation. Its absolute tolerance is 0.0001.
- The **threadgroup check** counts the participating threads in each of four groups.

**Submission to completion** measures elapsed time from just before committing the command buffer until the CPU finishes waiting. **GPU command time** uses the completed buffer’s start and end timestamps. Missing, zero or reversed timestamps leave both GPU time and copy rate unavailable.

**Logical copy rate** counts the bytes read and written. The unit test uses one million four-byte floats and a fixed GPU time of 0.125 seconds. Eight million bytes divided by 0.125 seconds gives 0.064 GB/s.

The shader performs an atomic increment per valid item. That overhead, caching and scheduling affect these small workloads. The counts describe completed work. They cannot establish simultaneous occupancy, hardware cycles, memory stalls, frame drops or physical memory bandwidth. Compare repeated runs under similar conditions.

## Battery

Use an unplugged iPhone with more than 20% charge. Tap **Start observation** and keep the Battery tab visible. The [sampler](App/BatterySampler.swift) checks the whole phone’s charge every 15 seconds and when thermal pressure changes. Tap **Stop observation** to finish early. On Simulator, expect a message that the battery gauge is unavailable.

The [observation](Sources/PerformanceCore/BatteryObservation.swift) ends after one hour, when you leave the tab or when the app becomes inactive. It also stops if a reading is unusable, charge rises or falls to 20% or less, you plug in the phone or thermal pressure gets too high. The last accepted interval stays visible. The app restores the previous battery-monitoring flag and leaves screen-lock and power settings alone.

A drop from 80% to 78% over ten minutes is two percentage points. Extrapolating gives 12 percentage points per hour. The app shows a rate only after at least ten minutes and a measurable drop. The gauge is coarse and includes other activity on the phone.

## Reports

Choose **Reports → Read latest reports** to request the most recent metrics and diagnostics already available for this app. A new installation may have no reports. The app listens for new reports until you leave the tab.

The [MetricKit reader](App/MetricKitSnapshot.swift) selects metrics and diagnostics independently by end date. Check each time window before comparing them. The app keeps displayed aggregates in memory and never uploads or exports diagnostic payloads.

## Tests

From the repository root on macOS 14 or later with Swift 6, Xcode and the Metal compiler installed, run

```sh
swift test
```

The Swift package checks battery limits, missing timestamps, counters and buffer geometry. The [integration test](Tests/PerformanceCoreTests/MetalIntegrationTests.swift) compiles the checked-in shader source and runs all four kernels on the Mac GPU. It skips when Metal is unavailable or thermal pressure is elevated. A skip leaves the GPU path unverified. Mac timings describe the Mac only.

Use **Product → Test** in Xcode for iOS unit tests and [UI performance measurements](UITests/BatteryEnduranceTest.swift). These cover app launch, scrolling and the complete workflow, including input preparation, CPU verification and UI interaction. For a compile-only check without launching a simulator, run

```sh
xcodebuild -project PerformanceLab.xcodeproj -scheme PerformanceLab \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build-for-testing
```

The checked-in project is ready to open. [project.yml](project.yml) is its optional XcodeGen specification. The original device-repair automation, placeholder app interactions, forced endurance loop and simulated cycle counters are omitted. No CI job or hardware test starts automatically.
