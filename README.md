# chemvanapp

Overview

This Flutter application is a field-focused chemical tracking and calculation tool designed for hydraulic fracturing operations. Its primary goal is to provide accurate, physics-based chemical volume tracking and independent verification of pump-reported values.

Instead of relying solely on what a pump computer claims was injected, the app calculates true delivered chemical volumes using configuration data, flow characteristics, and time-based math. This allows operators and engineers to identify discrepancies, drift, or misreporting in real time or after the job.

The app is intentionally lightweight, deterministic, and offline-friendly — built for use in the field, not as a cloud dashboard.

Core Concept

At its core, the app answers one question:

“How much chemical actually went downhole, based on measured inputs — not assumptions?”

It does this by:

Defining chemical and pump configurations

Calculating expected injection volumes from flow and timing

Comparing calculated volumes against pump-reported totals

Logging results for review and tuning

App Architecture (High Level)

Models define chemicals, presets, and calculation structures

Math helpers perform deterministic volume and rate calculations

Screens handle configuration, live calculations, tuning, and review

Service layer persists presets locally for repeatable jobs

No external dependencies, APIs, or black-box math.

Screens Breakdown
🏠 Home Screen

Purpose: Central navigation hub

Entry point for all workflows

Provides quick access to configuration, calculations, tuning, and logs

Designed for fast transitions in a field environment

⚙️ Configuration Screen

Purpose: Define the physical reality of the job

This screen is where accuracy starts.

Configure chemical properties and pump parameters

Set volumes, rates, and operational assumptions

Save and load presets for repeat jobs or similar wells

Everything downstream depends on this configuration being correct.

🧮 PPU Advisor Screen

Purpose: Calculate actual chemical delivery

This is the heart of the app.

Uses configured values to calculate expected injected volume

Compares calculated results against what the pump computer reports

Helps identify:

Over- or under-delivery

Calibration issues

Timing mismatches

Unit conversion errors

This screen exists specifically to challenge blind trust in pump totals.

🎛 PID Tuning Screen

Purpose: Analyze and refine control behavior

Provides tools to evaluate how pump control parameters affect delivery accuracy

Helps tune PID values to reduce oscillation, overshoot, or drift

Useful when calculated vs reported values consistently diverge

This screen bridges the gap between theory and real hardware behavior.

📜 Logs Screen

Purpose: Review what actually happened

Displays recorded calculation results

Allows post-job analysis and comparison

Useful for audits, troubleshooting, and operator feedback

Logs provide accountability and repeatability without relying on external systems.

Presets & Persistence

The app includes a simple local persistence layer:

Save job configurations as presets

Reload known-good setups instantly

Ensures consistency across stages, wells, or jobs

No cloud sync, no hidden state — presets are explicit and transparent.

Who This App Is For

Field engineers

Chemical operators

Pump specialists

Anyone who needs verifiable chemical delivery numbers, not estimates

It is especially useful in environments where reported pump data is trusted by default but not always correct.

What This App Is Not

Not a SCADA replacement

Not a cloud dashboard

Not a black-box optimizer

It’s a truth-checking tool — small, fast, and honest.
