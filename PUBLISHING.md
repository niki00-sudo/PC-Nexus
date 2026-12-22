# Publish PC Nexus on GitHub

1. Sign in to GitHub and open https://github.com/new.
2. Name the repository pc-nexus, set visibility to Public and use a description such as "Read-only Windows gaming diagnostics and frame-time analysis."
3. Leave README, gitignore and license initialization unchecked because the source bundle already includes them.
4. Open a terminal inside the extracted pc-nexus folder (the folder containing pc-nexus.ps1).
5. Run these commands, replacing YOUR-USERNAME with your own GitHub login.

    git init -b main
    git add .
    git status
    git commit -m "Initial PC Nexus v0.2.0 preview"
    git remote add origin https://github.com/YOUR-USERNAME/pc-nexus.git
    git push -u origin main

If Git asks for an author identity, configure it using your real preferred name and GitHub-provided noreply email. Authenticate through the official GitHub credential flow, never post credentials in chat or source code. Review the staged files before committing: never include personal capture CSVs, hardware reports, passwords or other private data.

After the first push:
- Check the Actions tab and resolve Windows CI failures before labeling a release stable.
- Confirm the repository is actually public.
- Test the live inventory on your own Windows PC; the CLI and GUI demo/model tests have been validated, but live GUI hardware and Windows PowerShell 5.1 still require testing.
- Add relevant topics (windows, gaming, diagnostics, powershell, frametime).
- Create a v0.2.0 preview release after testing; describe known limitations.
- Use genuine tester feedback to prioritize fixes; maintain the project responsibly.

The OpenAI Codex for Open Source program selects eligible maintainers. Creating a repository alone does not guarantee selection; submit accurate information about your involvement and real project adoption.