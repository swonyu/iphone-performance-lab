# iPhone Performance Lab

Run four small Metal workloads, observe a change in battery charge or inspect the latest MetricKit reports for the sample app. All three tools run locally. The interface supports English and Arabic.

## Quick start

Open [PerformanceLab.xcodeproj](PerformanceLab.xcodeproj) in Xcode and choose the **PerformanceLab** scheme. Select an iPhone simulator with iOS 17 or later, then choose **Product → Run**. The project uses Swift 6 and Apple frameworks. It has no external package dependencies.

On the **Metal** tab, tap **Run four checks**. The app generates inputs and compares each result with a CPU reference or an expected thread count. Results appear only after every check passes. If Metal is unavailable on your simulator, use the macOS tests below or select an iPhone you control. For a personal device, configure your own development team and unique bundle identifier in Xcode.

## Reading a sample

- The **buffer copy** checks all 65,539 floats, including the last partial threadgroup.
- The **matrix multiply** checks 391 values from multiplying a 17 × 16 matrix by a 16 × 23 matrix.
- The **dense layer** checks 49 outputs from 32 inputs with bias and GELU activation. Its absolute tolerance is 0.0001.
- The **threadgroup check** counts the participating threads in each of four groups.

**Submission to completion** measures elapsed time from just before committing the command buffer until the CPU finishes waiting. **GPU command time** uses the completed buffer’s start and end timestamps. Missing, zero or reversed GPU timestamps show as unavailable. The wall time never substitutes for a missing GPU timestamp.

**Logical copy rate** divides the bytes read and written by GPU command time, using decimal GB/s. The shader performs an atomic increment per valid item. That overhead, caching and scheduling affect these small workloads. The counts describe completed work. They cannot establish simultaneous occupancy, hardware cycles, memory stalls, frame drops or physical memory bandwidth. Compare repeated runs under similar conditions.

## Battery

Use an unplugged iPhone with more than 20% charge. Tap **Start observation** and keep the Battery tab visible. The app checks the whole phone’s charge level every 15 seconds and when thermal pressure changes. Tap **Stop observation** to finish early.

The observation ends after one hour or when the screen becomes inactive. It also stops on an unusable reading, rising charge, a power connection, low battery or elevated thermal pressure. The last accepted interval stays visible. The app restores the previous battery-monitoring flag and leaves screen-lock and power settings alone.

A drop from 80% to 78% over ten minutes is two percentage points. Extrapolating gives 12 percentage points per hour. The app shows a rate only after at least ten minutes and a measurable drop. The gauge is coarse and includes other activity on the phone. Simulator has no usable battery reading.

## Reports

Choose **Reports → Read latest reports** to request the most recent metrics and diagnostics already available for this app. While this tab is open, the app also listens for new reports. Switching tabs ends that subscription. Each report shows its own time window. A new installation may have no reports. The app retains only displayed aggregates in memory. It never uploads or exports diagnostic payloads.

## Tests

From the repository root on a Mac with Xcode and the Metal compiler installed, run

```sh
swift test
```

The Swift package checks battery edge cases, missing GPU timestamps, counter validation and buffer geometry. Its integration test compiles the checked-in shader source and runs the four kernels on the Mac GPU. It skips the GPU portion when Metal is unavailable or thermal pressure is elevated. Mac timings describe the Mac only.

Use **Product → Test** in Xcode for iOS unit tests and UI performance measurements. The UI tests measure app launch, scrolling and the complete checked workflow, including input preparation, CPU verification and UI interaction. For a compile-only check without launching a simulator, run

```sh
xcodebuild -project PerformanceLab.xcodeproj -scheme PerformanceLab \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build-for-testing
```

The checked-in project is ready to open. [project.yml](project.yml) is its optional XcodeGen specification. The original device-repair automation, placeholder app interactions, forced endurance loop and simulated cycle counters are omitted. No CI job or hardware test starts automatically.
