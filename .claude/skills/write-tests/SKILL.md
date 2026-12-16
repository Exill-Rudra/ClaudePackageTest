---
name: write-tests
description: Writes or plans xUnit tests for Phoenix logic in the Phoenix.xUnitTest project. Use whenever asked to write, add or plan tests: "write tests for how X works", "add unit tests", "cover X with tests", "test the pricing", "prove this fix with a test". Lists the cases first, isolates the code from SQL Server with a C# seam or stub (never a live or company database), then runs them or says exactly why they can't run here.
---

# write-tests

## 1. Read the project live (never from memory)
- `Phoenix.xUnitTest/Phoenix.xUnitTest.csproj`: target framework, xUnit version, and its `ProjectReference`s.
  Testing BLL code needs a reference to `PhoenixRepository/Phoenix.Repository.csproj`; adding one is a `.csproj`
  edit: **ask first**. Never add, remove or update a package (the developer decides).
- The existing tests (`git ls-files Phoenix.xUnitTest`): note any that can't pass anywhere (a hard-coded exe path)
  so you run only yours.

## 2. List the cases first (before any code)
- One line each: input → expected result, and where the rule comes from (`file:line`, the note). Cover the normal
  path, each branch (new vs existing line, UK vs non-UK, …), zero/empty values, rounding (which `MidpointRounding`)
  and any known quirk in the module note (`pricing.md` Known quirks), e.g. a whole-number SQL rate.
- Expected figures are worked out by hand from the code, never by running the code under test.

## 3. The seam (the logic reads SQL)
- Most BLL logic calls a DAL that runs a stored procedure or SQL function. Test it **without a database**: pass the
  looked-up values in (an existing parameter or overload), or put the arithmetic behind a small pure C# method
  that both the BLL and the test call. Name the seam and its cost in one line.
- A seam that changes money or data logic is a code change: plan it first (CLAUDE.md, Making a change).
- The choice of seam, stub or test database is **the developer's choice**: recommend one and say what it costs. **Never** a live
  or company database, a connection string, or `dotnet ef`.

## 4. Write, run, report
- One test class per area (`<Area>Tests.cs`), `[Theory]` + `[InlineData]` for case tables, names that say the
  rule and the case (`<Rule>_<Case>_<Expected>`).
- Run only them: `dotnet test Phoenix.xUnitTest --filter "FullyQualifiedName~<Class>"`. If they can't run, say
  exactly why (e.g. `net10.0-windows` needs Windows: run on Windows with that command; or the reference above is
  missing). Never claim a pass you didn't see.
- End with the case list for the PR (case → expected → pass / not run).
