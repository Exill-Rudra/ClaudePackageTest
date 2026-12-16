---
name: compat-check
description: Reports on Phoenix's NuGet packages and .NET versions: outdated, deprecated or vulnerable packages, obsolete-API warnings and framework support. Use when asked "are our packages up to date / risky / vulnerable?", "can we upgrade X?", "is X compatible with .NET 10?" or for a dependency or security audit. A report only: it never changes a package or project file (the developer decides).
---

# compat-check

**Report only.** Never add, remove or update a package or version, never edit a `.csproj`/`.props`, and **never
read `NuGet.config`** (or any config file).

## 1. What we use (read live, never from memory)
- `git grep -n -E 'PackageReference|TargetFramework' -- '*.csproj' '*.props'` → a table: package, version, which
  projects. The same package at different versions across projects is a finding.
- `Directory.Packages.props` / `Directory.Build.props`: use them if present.

## 2. Check it
- Run, per project that restores here: `dotnet list <project.csproj> package --vulnerable --include-transitive`,
  then `--outdated`, then `--deprecated`. These read the package feeds (network). Windows-only projects
  (`-windows` targets: PhoenixWin, SAGEService, xUnitTest) may not restore in WSL: say so.
- If `dotnet` is missing, a command fails or there is no network, say exactly that: **those results are
  "unknown", never a guess.** Advisory IDs and severities only as the tool printed them.
- Obsolete APIs: `CS0618`/`SYSLIB` warnings from a build you ran (`dotnet build <project> 2>&1 | grep -E
  'CS0618|SYSLIB'`), else "not checked".
- Known-old packages you can see from the name and version alone (e.g. a 1.x ASP.NET Core package on .NET 10):
  flag as "to check", not as a verdict.

## 3. Report
- **Answer** first: how many packages, how many with a problem, the worst one.
- Table: package · version · projects · problem (vulnerable: advisory + severity / deprecated: replacement /
  outdated: latest seen / unknown) · source (the command that showed it).
- **Fix version**: for each vulnerable package, the lowest version outside the advisory's affected range (the
  advisory page or `dotnet package search <id> --exact-match`); prefer it to a major upgrade. Unknown: say so.
- **Recommendation**: what to update first and why (vulnerable before outdated), the risk of each (breaking
  majors, DevExpress licence and designer, EF Core tooling), and that **the developer decides**; nothing was changed.
- **Not checked**: projects that didn't restore, commands that didn't run.
