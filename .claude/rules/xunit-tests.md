---
paths:
  - "Phoenix.xUnitTest/**"
---

# Phoenix.xUnitTest: the test project

- **What is there today**: xUnit 2.5.3 on `net10.0-windows`, **no `ProjectReference`** (so no Phoenix code can be
  tested yet), and one file `UnitTest1.cs` with a placeholder `Test1` and `AppStartupTime_ShouldBeUnderThreshold`,
  which starts a desktop exe from a hard-coded local path and fails on any other machine. [inferred from code: Phoenix.xUnitTest.csproj; UnitTest1.cs › Test1, AppStartupTime_ShouldBeUnderThreshold @ 5b26475]
- Testing BLL logic needs a reference to `PhoenixRepository/Phoenix.Repository.csproj`: a `.csproj` edit, so ask
  first; adding packages (e.g. a mocking library) is never done by Claude: name it and let the developer decide.
- Target `windows` means `dotnet test` runs on Windows only; from WSL, say the tests were written but not run.
- Run only the new tests (`dotnet test --filter`), never the startup-time test. How to write them: the `write-tests`
  skill (cases first, figures worked out by hand, the pricing quirks as cases).
