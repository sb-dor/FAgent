# Liquid Glass for a new project: plan

> **For agentic workers:** use superpowers:executing-plans. Steps use checkbox syntax.

**Goal:** the New project wizard offers Liquid Glass and writes its rule and code.

**Spec:** `docs/superpowers/specs/2027-01-02-liquid-glass-design.md`

**Architecture:** the files are assets in `assets/project_template/liquid_glass/`; what other template files need for glass
stands between `// {{#liquid_glass}}` and `// {{/liquid_glass}}` and goes or stays when the template is filled.

## Global constraints

- Off by default; nothing of glass in a project without it, no mark and no word.
- Texts of the app in both arb files, tests first, small commits.

## Review focus

- iOS taken off after the switch was turned on; the empty template or another type chosen after it.
- A monorepo: the code in the app, the rule at the root.
- An `AppDelegate.swift` of another layout: the step fails and says so.
- All built-in rules switched off: `docs/rules/` and `AGENTS.md` come from the glass alone.

## Tasks

- [ ] **1. Both themes** in the template's `app.dart`, for every project.
- [ ] **2. The rule** `liquid-glass.md`, and its test: no traces of the other app, its example is real code.
- [ ] **3. The code**: `lib/_core/glass/`, its test, the Swift part, the marks in the startup files.
- [ ] **4. Writing it**: `NewProjectRequest.liquidGlass` and `glass`, `lib/project_creation/data/liquid_glass_files.dart`.
- [ ] **5. The form**: the switch and its line, both languages.
- [ ] **6. The end**: a real project built for iOS, README, `docs/PLAN.md`, the full suite.
