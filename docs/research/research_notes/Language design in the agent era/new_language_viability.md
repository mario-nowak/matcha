# New language viability in the AI-agent era (2025–2026)

Research date: 2026-12-20. Scope: can a new systems language (no GC, memory safe through a simpler borrow model, Go-like readability, fast builds) still find a niche when most code is written by agents? Primary sources are preferred. Secondary sources are marked "(secondary)". Material before 2025-06 is marked "(background)".

## 1. Status and traction of young languages in 2025–2026

### Takeaway
Young languages still ship and grow, but traction comes from one or two flagship products or a corporate owner, not from broad use. The most important 2026 event for this question is that Bun, the flagship Zig product, left Zig for Rust after an 11-day agent-driven port, explicitly to get compiler-enforced memory safety. The closest direct competitor to the Matcha direction is Steve Klabnik's Rue (no GC, `borrow`/`inout` at the call site, mutable value semantics), which is young, small, and mostly AI-implemented.

### Cited Findings

GitHub stars (queried with `gh api` on 2026-12-20; a star count is a weak proxy for use):

| Repo | Stars | Last push |
|---|---|---|
| golang/go | 138,384 | 2026-12-18 |
| rust-lang/rust | 121,834 | 2026-12-20 |
| oven-sh/bun | 97,450 | 2026-12-20 |
| ziglang/zig (GitHub mirror; main repo moved to Codeberg) | 43,478 | 2026-12-09 |
| carbon-language/carbon-lang | 34,002 | 2026-12-20 |
| modular/modular (Mojo + MAX) | 30,306 | 2026-12-18 |
| gleam-lang/gleam | 22,140 | 2026-12-19 |
| odin-lang/Odin | 12,575 | 2026-12-20 |
| roc-lang/roc | 6,370 | 2026-12-20 |
| vercel-labs/zerolang | 5,833 | 2026-12-20 |
| ValeLang/Vale | 2,033 | 2026-09-23 |
| hylo-lang/hylo-old | 1,570 | 2026-12-15 |
| moonbitlang/core | 1,288 | 2026-12-20 |
| rue-language/rue | 1,231 | 2026-12-19 |

Source: GitHub REST API, `repos/<owner>/<name>`, queried 2026-12-20.

**Zig**
- Zig 0.15.1 shipped in August 2025 (0.15.0 was skipped) — [Zig 0.15.1 release notes](https://ziglang.org/download/0.15.1/release-notes.html); date from [Zenn (secondary)](https://zenn.dev/smallkirby/articles/feb8ceefaddbd0?locale=en).
- Zig 0.16.0 shipped in April 2026 and introduced "I/O as an Interface" — [Zig 0.16.0 release notes](https://ziglang.org/download/0.16.0/release-notes.html); [Simon Willison, 2026-04-15](https://simonwillison.net/2026/Apr/15/).
- Zig is still pre-1.0 in December 2026. A JetBrains interview from 2026-06-05 is titled "Why Zig isn't 1.0 yet" — [JetBrains blog](https://blog.jetbrains.com/blog/2026/06/05/why-zig-isn-t-1-0-yet/). Commentators guess late 2026 to 2027, with no official date — [cuberoot.me timeline (secondary)](https://next.cuberoot.me/code/language/zig).
- Zig moved its main repository from GitHub to Codeberg on 2025-11-26. Reasons given: GitHub Actions CI failures and discomfort with GitHub pushing Copilot features into the project — [ziglang.org news](https://ziglang.org/news/); [Techzine (secondary)](https://www.techzine.eu/news/devops/136914/zig-project-leaves-github-due-to-excessive-ai/).
- Synadia and TigerBeetle jointly pledged $512,000 to the Zig Software Foundation over two years — [cuberoot.me (secondary)](https://next.cuberoot.me/code/language/zig).
- Named production users in late 2026: Ghostty, TigerBeetle, Uber's cross-compilation infrastructure — [InfoQ, 2026-09-23](https://www.infoq.com/news/2026/09/andrew-kelley-zig-no-ai/).
- **Bun left Zig.** Anthropic acquired Bun in December 2025. The Bun team ported 535,496 lines of Zig to Rust in 11 days (2026-05-03 to merge on 2026-05-14), with about 64 parallel Claude instances at peak, 6,502 commits, a +1,009,272 line diff, and about $165,000 of API-priced tokens. v1.3.14 was the last Zig release — [Bun blog, "Bun in Rust"](https://bun.com/blog/bun-in-rust); [Simon Willison, 2026-07-08](https://simonwillison.net/2026/Jul/8/rewriting-bun-in-rust/); [The Register, 2026-05-14](https://www.theregister.com/devops/2026/05/14/anthropics-bun-rust-rewrite-merged-at-speed-of-ai/5240381). InfoQ frames the full effort as 4 months — [InfoQ](https://www.infoq.com/news/2026/09/bun-ai-rewrite-zig-rust-4-months/).
- Bun's stated reason: "a large percentage" of bugs were use-after-free, double-free, and leaks in error paths. The author says "Compiler errors are a better feedback loop than a style guide," and also "I don't blame Zig for that" and "Zig made Bun possible" — [Bun blog](https://bun.com/blog/bun-in-rust).
- Bun reports 100% of CI tests passing on all platforms after the port, 0 tests skipped or deleted. The test suite is in TypeScript, so it is independent of the implementation language — [Bun blog](https://bun.com/blog/bun-in-rust).
- Bun's post gives no Rust-vs-Zig compile-time numbers. It says the code is split into about 100 crates "so the Rust would compile faster" — [Bun blog](https://bun.com/blog/bun-in-rust).
- Andrew Kelley's reaction: "The main issue here had nothing to do with the language features of Zig vs Rust" — [InfoQ, 2026-09-23](https://www.infoq.com/news/2026/09/andrew-kelley-zig-no-ai/). The Register reports he called the rewrite "unreviewed slop" — [The Register via search summary (secondary)](https://www.theregister.com/devops/2026/05/14/anthropics-bun-rust-rewrite-merged-at-speed-of-ai/5240381).

**Mojo**
- Mojo hit 1.0 "with source stability" in August 2026 — [Modular, "Mojo 1.0 is here"](https://modular.com/blog/modular-26-5-mojo-1-0-is-here); [The Register, 2026-08-12](https://theregister.com/ai-and-ml/2026/08/12/modulars-mojo-programming-language-hits-10-milestone/5286545).
- Qualcomm closed its acquisition of Modular on 2026-07-29. The Mojo compiler was open-sourced under Apache 2.0 with LLVM exceptions on 2026-08-18 — [Phoronix](https://phoronix.com/news/Modular-Mojo-Open-Source); [Simon Willison, 2026-08-18](https://simonwillison.net/2026/Aug/18/mojo-is-now-open-source/).
- Mojo 1.1 accepts community contributions to the compiler — [Phoronix](https://www.phoronix.com/news/Mojo-1.1-Released). I did not confirm this on a Modular page.
- "Python superset" is no longer an accurate description. Simon Willison calls it Python-inspired, "if not 100% compatible" — [Simon Willison, 2026-08-18](https://simonwillison.net/2026/Aug/18/mojo-is-now-open-source/).

**MoonBit**
- Beta announced 2025-06-18 with an "AI-native toolchain" — [MoonBit blog, Beta Preview](https://www.moonbitlang.com/blog/beta-preview).
- MoonBit 1.0 was announced on 2026-11-24 at the IDEA Conference in Shenzhen by Zhang Hongbo. Backends: JavaScript, WebAssembly, native. Claimed features: Wasm-based language-level sandbox and built-in formal verification — [Pandaily (secondary)](https://pandaily.com/idea-moonbit-1-0-programming-language-ai-agents). I found no English primary 1.0 release note.
- Backed by the IDEA research institute in Shenzhen (state-linked research funding) — [agentlanguages.dev listing](https://agentlanguages.dev/).

**Gleam**
- Gleam was "second most admired" in the 2025 Stack Overflow survey at about 70% — [byteiota (secondary)](https://byteiota.com/gleam-hits-70-admiration-in-stack-overflow-survey-2025/). Thoughtworks put Gleam in "Assess" in April 2025 — same source.
- A 2026 study calls Gleam and MoonBit "no-resource" languages. Before March 2024 there were only 560 Gleam and 7 MoonBit GitHub repositories — [Giagnorio, Martin-Lopez, Bavota, arXiv:2606.16827, June 2026, accepted in IEEE TSE](https://arxiv.org/abs/2606.16827); repo counts via [Hugging Face paper page](https://huggingface.co/papers/2606.16827).

**Roc**
- Roc replaced its ~300K-line Rust compiler with a Zig rewrite. Reasons include reusing Zig's MIT-licensed LLVM bitcode generation — [Feldman gist](https://gist.github.com/rtfeldman/77fb430ee57b42f5f2ca973a3992532f); [developersdigest (secondary)](https://www.developersdigest.tech/blog/roc-rust-to-zig-rewrite-feldman).
- AI assistants moved from mechanical test porting to "architectural collaboration" during the rewrite — [GOTO Unscripted with Anjana Vakil](https://gotopia.tech/articles/442).

**Rue (closest analogue to Matcha)**
- Rue "is a systems programming language that aims to provide memory safety without garbage collection." Started December 2025 by Steve Klabnik — [The Register, 2026-01-03](https://www.theregister.com/2026/01/03/claude_copilot_rue_steve_klabnik/).
- Klabnik's design questions: "What if we were willing to make things a little bit, but not too much, less performant, in exchange for ease of use?" and "the 'memory safe, yet no tracing [garbage collector]' space is just under-explored generally" — [The Register](https://www.theregister.com/2026/01/03/claude_copilot_rue_steve_klabnik/).
- Rue uses affine types and mutable value semantics with no first-class references. It offers `borrow` and `inout` instead of `&T` and `&mut T`, marked at the call site. `inout` cannot be stored in data structures — [tinycomputers review (secondary)](https://tinycomputers.io/posts/rue-programming-language-review.html); [daleseo.com (secondary, Korean)](https://daleseo.com/rue-lang/).
- Known limitation: concurrent reads and partial borrows may be hard to express with the `inout` model alone — [daleseo.com (secondary)](https://daleseo.com/rue-lang/).
- Repo description: "A programming language that is higher level than Rust but lower level than Go. Someday, anyways." 1,231 stars — [GitHub API, rue-language/rue](https://github.com/rue-language/rue).
- The site says Rue is "designed by Steve Klabnik and implemented primarily by Claude" — via [tinycomputers (secondary)](https://tinycomputers.io/posts/rue-programming-language-review.html). About 70k lines of Rust after two weeks — [The Register](https://www.theregister.com/2026/01/03/claude_copilot_rue_steve_klabnik/).
- Klabnik: "If nobody ever uses it, that's fine by me" — [The Register](https://www.theregister.com/2026/01/03/claude_copilot_rue_steve_klabnik/).

**Others**
- Carbon: still experimental, "not ready for use," nightly toolchains only. 0.1 slipped to "end of 2026 at the soonest" — [oleksiyp knowledge base (secondary)](https://github.com/oleksiyp/knowledge-bases/blob/main/kb/langs-kb/ideas/memory-safety/cpp-successor-languages.md); [Wikipedia](https://en.wikipedia.org/wiki/Carbon_(programming_language)).
- Hylo: mutable value semantics, no references, research status — [oleksiyp knowledge base (secondary)](https://github.com/oleksiyp/knowledge-bases/blob/main/kb/langs-kb/ideas/memory-safety/cpp-successor-languages.md). The GitHub repo is now named `hylo-lang/hylo-old` — [GitHub API].
- Vale: one source says its site now states Vale is archived — [oleksiyp knowledge base (secondary)](https://github.com/oleksiyp/knowledge-bases/blob/main/kb/langs-kb/ideas/memory-safety/cpp-successor-languages.md). Contradicted in part by GitHub: the repo is not flagged archived, but the last push was 2026-09-23 — [GitHub API].
- Odin: production use (e.g. JangaFX tools), still pre-1.0, monthly dev releases through dev-2026-09 — [Wikipedia](https://en.wikipedia.org/wiki/Odin_(programming_language)); [Java Code Geeks, Oct 2026 (secondary)](https://www.javacodegeeks.com/2026/10/odin-zig-and-jai-three-bets-on-what-replaces-c-in-games-and-embedded.html).
- Jai: still closed beta as of 2026-02-24. First game, Order of the Sinking Star, scheduled for 2026-10-08 — [Mr. Phil Games (secondary)](https://www.mrphilgames.com/blog/jai-in-2026); [byteiota (secondary)](https://byteiota.com/jai-programming-language-jonathan-blow-2026/).
- Vercel Zero: agent-first systems language from Vercel Labs, released about 2026-05-15, v0.1.x, Apache 2.0, 5,833 stars — [InfoQ](https://infoq.com/news/2026/08/vercel-ships-zero-ai); [MarkTechPost](https://www.marktechpost.com/2026/05/17/vercel-labs-introduces-zero-a-systems-programming-language-designed-so-ai-agents-can-read-repair-and-ship-native-programs/).

### Inferences
- The young languages with real traction each have a "killer app" or a large backer: Zig (Bun, TigerBeetle, Ghostty), Mojo (Modular, now Qualcomm), MoonBit (IDEA), Carbon (Google), Zero (Vercel). Languages without one (Vale, Hylo) stalled. A solo language needs its own flagship program to be credible.
- The Bun case is double-edged for Matcha. It shows agents can port half a million lines in days, so switching costs between languages are now low. That cuts both ways: users can move to a new language cheaply, and they can leave it cheaply.
- Bun moved toward compiler-enforced memory safety, not away from it. That supports the "memory safe, no GC" thesis. But Bun picked the established safe language (Rust), not a simpler new one.
- Rue occupies almost exactly the Matcha design point (no GC, call-site `borrow`/`inout`, "higher level than Rust, lower level than Go"). It has a famous author and still only ~1.2k stars. Matcha should study Rue's design and its known limits (partial borrows, concurrent reads) before claiming novelty.

### Gaps
- No primary Ghostty 2026 status was found. No primary source for the TigerBeetle/Synadia pledge.
- Carbon, Hylo, Vale, and Jai status rests mostly on secondary sources. The `hylo-old` rename suggests a restart, but I found no announcement.
- No reliable usage numbers (downloads, job postings) for any of these languages. Stars only.
- Whether Jai's game shipped on 2026-10-08 is unconfirmed.

## 2. What language designers say about LLMs and adoption

### Takeaway
Designers split into two camps. Feldman (Roc), Willison, Klabnik, and Modular say LLMs make new languages easier to launch, because a short primer in context is enough and agents port libraries fast. Kelley (Zig) rejects LLM contributions entirely. Lattner says a language "for LLMs" makes no sense and that readability matters more than writability. Valim argues stability, immutability, and documentation matter more than corpus size.

### Cited Findings
- **Richard Feldman (Roc), Changelog #645, 2025-06-11 (background, just before window):** "My opinion on that has actually completely 180-ed since I actually tried it." "I actually think it might be easier than ever for a new language to break out." He compares the training-data gap to Rust's early lack of a C++ ecosystem: a downside early on that fades with adoption. Roc ships "a little primer for a large language model" in its built-ins docs. Without enough examples the model "will just make something up," sometimes "hallucinates some Haskell." Zig is "plenty well represented in Claude's dataset." His porting workflow: have Claude "port over all the tests first," review them, then port the implementation — [Changelog #645](https://changelog.com/podcast/645).
- **Richard Feldman, GOTO, 2026:** guardrails belong in the code (invariants, automated feedback loops), not in prompts — [gotopia.tech](https://gotopia.tech/articles/442).
- **Simon Willison, 2025-11-07:** "My hunch is that existing LLMs make it _easier_ to build a new programming language in a way that captures new developers." Core syntax, memory management, and concurrency fit "in a few thousand tokens of text." He proposes shipping a Skills-style doc and a compiler/linter for an agent loop — [Simon Willison](https://simonwillison.net/2025/Nov/7/llms-for-new-programming-languages/).
- **Chris Lattner (Mojo), Pragmatic Engineer, 2025-11-05 (episode summary, not transcript):** "A new programming language for LLMs doesn't make sense." "The readability of a programming language is more important than how easy it is to write it." With more agent-written code, the most powerful languages will be expressive and readable — [Pragmatic Engineer](https://newsletter.pragmaticengineer.com/p/from-swift-to-mojo-and-high-performance).
- **Modular, 2026-05-13:** "Mojo is still a young language and LLMs haven't been trained on lots of Mojo code." Skills act as an adapter that corrects misconceptions. Mojo 1.0 stability helps because languages that change less are easier for LLMs — [Modular blog](https://modular.com/blog/translating-to-mojo-via-ai-agents).
- **Andrew Kelley (Zig), 2026:** Zig's Code of Conduct has a "Strict No LLM / No AI Policy." It covers code, comments, issues, PRs, and bug-tracker replies. Kelley calls AI contributions "invariably garbage" and says "If I say none whatsoever, then it's a very easy policy to enforce." His argument is reviewer capacity and that AI-assisted drive-by contributors do not become core team members — [InfoQ, 2026-09-23](https://www.infoq.com/news/2026/09/andrew-kelley-zig-no-ai/); [Simon Willison, 2026-04-30](https://simonwillison.net/2026/apr/30/zig-anti-ai); [Slashdot (secondary)](https://developers.slashdot.org/story/26/05/31/013213/zig-bans-ai-code-contributions-because-theyre-invariably-garbage).
- **José Valim (Elixir), 2026-02-05:** cites Tencent AutoCodeBench: Elixir had "the highest completion rate across models when compared among 20 different programming languages"; "97.5% of Elixir problems were solved by at least one model"; "Claude Opus 4 scored 80.3% on Elixir, followed by C# at 74.9% and Kotlin at 72.5%." His reasons: immutability ("no spooky action at a distance"), testable docs, a decade of stability, and warnings instead of hard errors so iteration is not blocked — [Dashbit](https://dashbit.co/blog/why-elixir-best-language-for-ai).
- **Steve Klabnik (Rue), 2026-01:** "I've gotten much farther on this project than I would have otherwise without it." LLMs "have a low skill ceiling to get started, but a pretty high one to use most effectively" — [The Register](https://www.theregister.com/2026/01/03/claude_copilot_rue_steve_klabnik/).
- **Anders Hejlsberg / GitHub, Octoverse 2025:** TypeScript passed Python and JavaScript in August 2025 to become #1 on GitHub, adding over 1 million contributors. GitHub attributes this partly to typed languages being more reliable with agents: "Strongly typed languages give AI much clearer constraints." GitHub presents this as correlation — [GitHub Octoverse 2025](https://github.blog/news-insights/octoverse/octoverse-a-new-developer-joins-github-every-second-as-ai-leads-typescript-to-1/); [GitHub, "Why AI is pushing developers toward typed languages"](https://github.blog/ai-and-ml/llms/why-ai-is-pushing-developers-toward-typed-languages).
- **GitHub developer advocate Andrea Griffiths:** she has seen "AI-first" language experiments but "nothing with meaningful adoption yet" — [The New Stack](https://thenewstack.io/ai-programming-languages-future/).

### Inferences
- The designers most optimistic about new languages (Feldman, Willison, Klabnik) actually used agents on their own language. The pessimistic signal comes from contributor-management (Kelley), not from agents failing to write Zig.
- Lattner's "readability over writability" matches the Matcha thesis that memory annotations must be easy to skim. It is a statement of a design value, not evidence.
- Valim's argument implies that stability and one canonical way to do things may matter more than corpus size. A new language can control those two properties. It cannot control corpus size.

### Gaps
- I found no primary statement from Louis Pilfold (Gleam) on LLMs and adoption. Only third-party commentary.
- I found no 2025–2026 statement from Niko Matsakis on LLMs and new languages.
- The Lattner quotes come from an episode summary, not a transcript.
- I could not read the Tencent AutoCodeBench paper directly.

## 3. Strategies new languages use to close the training-data gap

### Takeaway
By 2026 the standard kit is: llms.txt, an official Agent Skills package, a docs MCP server, and structured (JSON) compiler diagnostics with stable error codes. Mojo has the most complete kit. Research shows that further pre-training on the new language gives the largest gains, but that is out of reach for a solo project.

### Cited Findings
- **Mojo:** publishes `mojolang.org/llms.txt` and section files. Official skills in `modular/skills` follow the Agent Skills standard (install with `/plugin marketplace add modular/skills` or `npx skills add modular/skills`). A docs MCP server runs at `https://mojo-mcp.modular.com/mcp/`. The repo ships CLAUDE.md with AGENTS.md as a symlink — [Modular docs, coding assistants](https://docs.modular.com/coding-assistants/); [Mojo skills](https://mojolang.org/docs/tools/skills/); [mojolang.org/llms.txt](https://mojolang.org/llms.txt).
- **Mojo result:** with skills, Claude Code (Opus 4.7) updated 5 of 5 sampled community Mojo projects to Mojo 1.0 beta 1 "with no other assistance." A customer ported CUDA/SYCL navigation kernels to Mojo with Claude: 15.973 ms vs 16.358 ms for the original — [Modular, 2026-05-13](https://modular.com/blog/translating-to-mojo-via-ai-agents).
- **Roc:** a markdown LLM primer in the built-ins docs, meant to be pasted into an LLM or a `.rules` file — [Changelog #645](https://changelog.com/podcast/645).
- **MoonBit:** markets an "AI-native toolchain." MoonBit Pilot is its own coding agent. Native semantic search lets agents avoid grep-style search — [MoonBit Beta Preview](https://www.moonbitlang.com/blog/beta-preview); [MoonBit Pilot](https://www.moonbitlang.com/blog/intro-moonbit-pilot).
- **Vercel Zero:** compiler emits JSON diagnostics with stable codes (for example `NAM003`, unknown identifier) and typed repair metadata. `zero fix --plan --json` returns machine-readable fix plans. `zero explain` gives structured explanations — [MarkTechPost](https://www.marktechpost.com/2026/05/17/vercel-labs-introduces-zero-a-systems-programming-language-designed-so-ai-agents-can-read-repair-and-ship-native-programs/); [Coddy docs](https://coddy.tech/docs/zero/json-diagnostics). Critics note Rust already has `--error-format=json` — [thetechvillain (secondary)](https://thetechvillain.substack.com/p/zero-the-new-programming-language).
- **Elixir/Phoenix:** Chris McCord wrote an AGENT.md to teach agents idiomatic Elixir (October 2025) — [The New Stack](https://thenewstack.io/phoenix-creator-argues-elixir-is-ais-best-language/).
- **Go:** commenters point to `go fix` in Go 1.26 as a way to modernize code without the model needing new-version training data — [Hacker News thread on "A case for Go as the best language for AI agents"](https://news.ycombinator.com/item?id=47222270) (pointer only).
- **Research:** for no-resource languages (Gleam, MoonBit), further pre-training gives the largest gains, but it hurts instruction following in instruction-tuned models. The authors fix this with a weight-difference transfer from an instruction model — [arXiv:2606.16827](https://arxiv.org/abs/2606.16827). Compiler-guided inference-time adaptation improved GPT-5 in Idris — [arXiv:2602.11481](https://arxiv.org/html/2602.11481).
- **Bias evidence:** all tested LLMs strongly prefer Python as default language — [arXiv:2503.17181 (background, March 2025)](https://arxiv.org/pdf/2503.17181).

### Inferences
- For a solo project, the feasible strategies are: a short, complete language primer (Willison's "few thousand tokens"), an Agent Skills package, JSON diagnostics with stable codes and fix suggestions, and a fast compile loop. Pre-training is not feasible.
- Fast builds matter more in the agent era because the agent loop is compile → read error → fix. This supports the Matcha goal of fast builds. I found no study that isolates compile speed as a factor in agent success.
- Stability matters. Modular and Valim both say a language that changes less is easier for LLMs. A pre-1.0 language that keeps breaking syntax pays an extra cost.

### Gaps
- I found no official MCP server, llms.txt, or skills package for Zig or Gleam. I did not search each language separately, so absence is not confirmed.
- No measured comparison of "primer in context" vs "no primer" for a new language was found.

## 4. Does being hard for agents kill adoption, or do agents grow new ecosystems faster?

### Takeaway
Evidence points both ways, and the stronger 2026 evidence is about porting speed. Agents port large codebases between languages in days (Bun: 535k lines in 11 days). This lowers the cost of building a new ecosystem, but it equally lowers the cost of leaving one. Zero-shot agent quality on truly new languages is poor, and industry momentum flows to established typed languages (TypeScript #1).

### Cited Findings
- **Against new languages:** LLM training data favours established languages. A TechRxiv paper (January 2026) says Mojo, Julia, Rust, and Zig are held back more by tooling bias than technical limits — [TechRxiv](https://www.techrxiv.org/doi/pdf/10.36227/techrxiv.176789887.71347340/v1). LangPop (May 2026) says an AI-native language is plausible but will not show in popularity indices before the end of the decade — [LangPop](https://langpop.com/blog/how-ai-is-changing-language-popularity).
- **Against:** TypeScript became #1 on GitHub in August 2025, which GitHub links to AI and typed-language reliability — [GitHub Octoverse 2025](https://github.blog/news-insights/octoverse/octoverse-a-new-developer-joins-github-every-second-as-ai-leads-typescript-to-1/).
- **Against:** Gleam and MoonBit are "no-resource" languages, and models need extra pre-training to do well on them — [arXiv:2606.16827](https://arxiv.org/abs/2606.16827). A Chinese write-up reports zero-shot performance drops sharply, often from syntax errors — [BAAI hub (secondary, unverified numbers)](https://hub.baai.ac.cn/view/56015).
- **Against:** Wasp reportedly found a better language design could not compete with TypeScript's library and training-data volume — cited in [Andrei Pfeiffer blog (secondary, anecdotal)](https://andreipfeiffer.dev/blog/2026/llms-and-programming-languages-evolution).
- **For:** Feldman says porting libraries is much easier: port the tests first, review them, port the implementation — [Changelog #645](https://changelog.com/podcast/645).
- **For:** Agents ported Bun from Zig to Rust in 11 days with 100% CI pass — [Bun blog](https://bun.com/blog/bun-in-rust). An agent updated 5 of 5 community projects to Mojo 1.0 beta 1 using skills — [Modular](https://modular.com/blog/translating-to-mojo-via-ai-agents).
- **For:** Klabnik built ~70k lines of a new language compiler in about two weeks with Claude — [The Register](https://www.theregister.com/2026/01/03/claude_copilot_rue_steve_klabnik/).
- **For:** Elixir, a mid-sized language, tops Tencent AutoCodeBench across 20 languages, so corpus size alone does not decide agent success — [Dashbit](https://dashbit.co/blog/why-elixir-best-language-for-ai).
- **Mixed:** an HN commenter cites a benchmark with Rust at 61% first-pass correctness vs 88% for C#. Others say Rust's strict compiler gives agents better feedback but slow builds hurt — [Hacker News](https://news.ycombinator.com/item?id=47222270) (pointer only, benchmark unverified).
- **Mixed:** Zig's ban on LLM contributions, per one report, pushed Bun to fork Zig before leaving it — [aiweekly (secondary, unverified)](https://aiweekly.co/alerts/zig-bans-llm-contributions-forcing-bun-to-fork).

### Inferences
- "Agents can't write it" is a solvable problem for a language that looks like existing ones. It is a real problem for a language with novel syntax or novel semantics. Matcha's risk is the memory annotations: if they look unlike Rust, Swift, or Hylo, agents will hallucinate Rust-style lifetimes.
- The Bun case shows agents work well when a language-independent test suite exists. A new language that makes porting easy (C interop, test-first porting) benefits from agents. One that needs hand-written bindings does not.
- Low switching cost also means a new language must offer a lasting advantage (safety, readability, speed), not novelty. The user's "readable memory annotations for human review of agent code" is that kind of advantage, if it holds.
- Policy matters too. Zig's anti-LLM stance coincided with losing its largest user. A new language in 2026 that rejects agent workflows starts with a handicap.

### Gaps
- No controlled study compares ecosystem growth of a new language with and without agent-assisted porting.
- No data on whether Bun's move changed Zig adoption.
- The Rust-vs-C# first-pass numbers and the Bun fork claim are unverified.

## 5. Languages or projects that pitch "easy for humans to review agent code" or "safe target for agents"

### Takeaway
There is a crowded but immature field. agentlanguages.dev tracks 75 "languages designed for AI agents to write," almost all solo projects at "early" or "working compiler" stage. Most bet on verification (contracts, Z3, effects) or token efficiency, not on human readability. Few target the exact Matcha niche: a readable, memory-safe, no-GC systems language for humans to review. Rue and Vercel Zero are the nearest systems-language pitches.

### Cited Findings
- agentlanguages.dev (as of 2026-12-20) tracks 75 languages in three camps: Syntactic, Verification, Orchestration — [agentlanguages.dev](https://agentlanguages.dev/).
- Examples with explicit human-review pitches: Sigil ("Humans review the compiler-generated spec rather than the code"); Vera ("The model doesn't need to be right. It needs to be checkable."); Faber Romanus (agents author, humans read); Edict ("No human writes Edict. No human reads Edict source.") — [agentlanguages.dev](https://agentlanguages.dev/).
- Systems-language entries in the directory: Zero (Vercel Labs, agent-first, sub-10 KiB binaries); Rattle (listed as "Rust-like systems language with a verified backend," backer listed as Anthropic); Millipede (restricted low-level language embedded in Lean 4, listed under Graydon Hoare, "Written by LLM agents under one person's direction"); Sweat (ownership checks and `@forbid(unsafe)`); With; qq; Valea; Omega — [agentlanguages.dev](https://agentlanguages.dev/). I did not verify Rattle or Millipede with their authors.
- Many directory entries show "no commits since" early or mid 2026 — [agentlanguages.dev](https://agentlanguages.dev/).
- Vercel Zero: "a systems language built so AI agents can read errors, fix them, and ship native binaries." Its author says it is unlikely to feel pleasant to write by hand — [alexcloudstar (secondary)](https://alexcloudstar.com/blog/vercel-zero-language-ai-agents-2026/). One critic calls Zero "basically Rust" — [thetechvillain](https://thetechvillain.substack.com/p/zero-the-new-programming-language).
- A December 2026 comparison of MoonBit, Zero, NanoLang, Mojo, and midad concludes "None of the five below is the answer" — [DEV Community](https://dev.to/elbayoumi/five-languages-for-agent-written-code-compared-honestly-22b5).
- Bun's position: compiler-enforced ownership beats style guides for code written at scale. Review of a million-line PR relied on a language-independent test suite and adversarial agent reviewers, not human line-by-line reading — [Bun blog](https://bun.com/blog/bun-in-rust).
- Lattner: readability over writability as agents write more code — [Pragmatic Engineer](https://newsletter.pragmaticengineer.com/p/from-swift-to-mojo-and-high-performance).

### Inferences
- The "agent-first" field optimizes for the machine (JSON ASTs, tokens, Z3). The Matcha pitch optimizes for the human reviewer. That is a less crowded position, and Lattner's view supports it.
- Bun's review model (tests plus adversarial agents) is a counter-argument: at million-line scale, humans did not read the code. Human-readable annotations matter most for focused review of smaller diffs, not for bulk ports.
- The 75-entry directory with many stale projects shows that launching an "AI-era language" is now cheap. Differentiation and sustained work, not the launch, decide survival.

### Gaps
- No user-study evidence that any language makes agent code easier for humans to review.
- Rattle (Anthropic) and Millipede (Graydon Hoare) entries rest only on the directory listing.
- No adoption numbers for any "agent-first" language beyond GitHub stars (Zero: 5,833).
