# LLM coding agent performance by programming language (state as of December 2026)

## Q1: Multi-language benchmarks. How do Rust, Go, Zig, C++, TypeScript, and Python compare for the newest frontier models?

### Takeaway
On repository-level issue benchmarks, Rust does not hurt frontier agents. Rust is often the best language, Go is often the worst, and C/C++ is weak. For top models, the gaps between mainstream languages are now smaller than the gaps between benchmarks, harnesses, and repositories. No benchmark measures Zig.

### Cited Findings
- SWE-bench Multilingual (300 tasks, 9 languages, 2025): with SWE-agent, Claude 3.7 Sonnet resolves 43% on Multilingual vs 63% on SWE-bench Verified. Rust has the highest resolution rate and C/C++ the lowest. — [swebench.com Multilingual](https://swebench.com/multilingual)
- Per-language figures quoted from the same 2025 swebench.com page (model not stated by the aggregator): Rust 58.1%, Java 53.5%, TS+JS 34.9%, Go 31.0%, C++ 28.6%. — [idvork.in aggregator, citing swebench.com](https://idvork.in/ai-coding-by-language) (secondary source, treat as approximate)
- Claw-SWE-Bench (arXiv 2606.12344, June 2026, v2 later): 350 tasks, non-Python from SWE-bench Multilingual, Python from SWE-bench Verified-Mini, OpenClaw harness, one run per model. Per-language resolve rates: GPT 5.5 = Rust 93.0, Java 86.0, C/C++ 81.0, JS/TS 79.1, Python 78.0, Go 61.9 (total 78.0). Claude Opus 4.7 = Rust 88.4, Java 86.0, Python 82.0, JS/TS 81.4, C/C++ 71.4, Go 61.9 (total 77.1). — [Claw-SWE-Bench, Table F.2](https://arxiv.org/html/2606.12344v2)
- Claw-SWE-Bench: Rust is the best language for 7 of 11 models. Go is the worst language for all 11 models (33.3% to 64.3%), 10 to 22 pp below each model's mean. The paper gives no explanation for the Go result. — [Claw-SWE-Bench](https://arxiv.org/html/2606.12344v2)
- Contamination note in Claw-SWE-Bench: some SWE-bench Multilingual containers kept git history after the base commit, including the reference fixes. After the authors removed it, Pass@1 dropped for all eight models tested, by up to 8.0 pp (Opus 4.7). — [Claw-SWE-Bench](https://arxiv.org/html/2606.12344v2)
- Aggregate SWE-bench Multilingual scores in 2026 conflict by source: Mercor lists Opus 5 (Max) at 96.2%, GPT-6 Astra 84.9%, GPT-6.1 Sol 84.9%, Gemini 3.1 Pro 65.1%. BenchLM (29 July 2026) lists Opus 5 at 89.5%, Opus 4.8 at 84.4%. Wizwand (Feb 2026, OpenHands) lists Opus 4.5 at 77.5 and Gemini 3 Pro at 65. — [Mercor leaderboard](https://www.mercor.com/apex/oss-benchmarks/oss-swe-bench-multilingual-leaderboard/sample-task/); [BenchLM](https://benchlm.ai/benchmarks/swe-bench-multilingual); [Wizwand](https://www.wizwand.com/sota/coding-on-swe-bench-multilingual)
- Multi-SWE-bench (ByteDance, April 2025, NeurIPS 2025, background): 1,632 issues in 7 languages (Java, TS, JS, Go, Rust, C, C++). Go 428, Rust 239, TS 224 instances. Go and Rust "generally outperform TS and JS but fall behind Java". Best per-language with Claude 3.7 Sonnet: Java 23.4%, Rust 15.9%, C++ 14.7%, TS 11.6%, C 8.6%, Go 7.5%, JS 5.1% (Python on SWE-bench Verified: 52.2%). — [Multi-SWE-bench paper](https://arxiv.org/html/2504.02605v1); [leaderboard](https://multi-swe-bench.github.io/#/); numbers via [idvork.in](https://idvork.in/ai-coding-by-language)
- Rust-SWE-bench (arXiv 2602.22764, Feb 2026, ICSE 2026): 500 tasks from 34 Rust repositories. ReAct-style agents resolve up to 21.2%. RustForger with Claude 3.7 Sonnet reaches 28.6%. The main difficulties are repository-wide structure and "Rust's strict type and trait semantics". Issue reproduction is critical. — [Rust-SWE-bench](https://arxiv.org/abs/2602.22764)
- SWE-Bench ProMax (arXiv 2608.09802, Aug 2026, multilingual refactoring): Claude Sonnet 4.6 leads on TypeScript (53.6%) and Rust (63.6%). — [SWE-Bench ProMax](https://arxiv.org/pdf/2608.09802) (from search snippet, not read in full)
- AutoCodeBench (Tencent, Aug 2025, 20 languages, background): Claude Opus 4 scores Python 40.3%, Swift 50.0%, Elixir 80.3%. A low-resource language (Elixir) scores far above Python here. — [AutoCodeBench](https://arxiv.org/abs/2508.09101), numbers via [idvork.in](https://idvork.in/ai-coding-by-language)
- JetBrains Kotlin Benchmark (100 tasks, updated 20 Nov 2026): Claude Code + Opus 5.5 75.3%, Codex + GPT 6 Astra 70.7%. — [kotlinlang.org benchmark](https://kotlinlang.org/benchmark/), via [idvork.in](https://idvork.in/ai-coding-by-language)
- Zig: no benchmark number found in any multilingual benchmark. — [idvork.in](https://idvork.in/ai-coding-by-language)

### Inferences
- Rust's strong results on SWE-bench Multilingual and Claw-SWE-Bench contradict the idea that a borrow checker makes agents fail. But the Rust tasks come from a small set of popular repos (likely in training data), so the result may reflect task selection more than the language.
- Go's consistent last place on Claw-SWE-Bench is surprising, because Go is simple and builds fast. This is weak evidence that build speed alone does not decide agent success on issue benchmarks. The cause is unknown (task difficulty, repo choice, or test setup are possible).
- Per-language samples are small (Claw-SWE-Bench has roughly 40 to 45 tasks per language, inferred from scores like 61.9 = 26/42). One task changes a score by about 2 pp.
- Benchmark harness and settings change aggregate scores by 5 to 10 pp for the same model. Cross-benchmark language comparisons are not reliable.

### Gaps
- No public per-language breakdown of SWE-bench Multilingual for Opus 5 / 5.5, GPT-6.x, or Gemini 3.x was found.
- Aider polyglot (225 Exercism exercises in C++, Go, Java, JS, Python, Rust) publishes only aggregate scores, so no per-language comparison was found from it.
- SWE-PolyBench 2026 per-language numbers were not found.
- No benchmark covers Zig, Odin, Mojo, or other new systems languages at repository level.

## Q2: Does compiler and type-checker feedback (for example Rust's borrow checker) help or hurt agents?

### Takeaway
Evidence points to "helps, with caveats". Type errors dominate LLM compile errors, and feeding compiler errors back (or checking during generation) raises compile and pass rates. The main risks are that agents silence the checker (unsafe, clones, casts) and that compile-success does not mean functional correctness.

### Cited Findings
- Type-Constrained Code Generation (Mündler, He, Wang, Sen, Song, Vechev, April 2025, PLDI 2025, DOI 10.1145/3729274): type-constrained decoding for TypeScript "reduces compilation errors by more than half" and significantly increases functional correctness on HumanEval and MBPP. — [arXiv 2504.09246](https://arxiv.org/abs/2504.09246)
- GitHub (Cassidy Williams, 8 Jan 2026) cites that study for the claim that 94% of LLM-generated compilation errors were type-check failures. GitHub uses it to explain why AI pushes developers toward typed languages. — [GitHub blog](https://blog.github.com/ai-and-ml/llms/why-ai-is-pushing-developers-toward-typed-languages/)
- Octoverse 2025: TypeScript became the most used language on GitHub in August 2025. It gained over 1 million contributors (+66% YoY), to about 2.6 million. Luau grew 194% and Typst 108%. GitHub calls the AI link "correlative evidence". — [GitHub blog](https://blog.github.com/ai-and-ml/llms/why-ai-is-pushing-developers-toward-typed-languages/)
- Generative Compilation (arXiv 2607.13921, July 2026): compiler feedback on partial programs during generation, via a "sealor" that completes partial programs so rustc can check them. It is the first partial-program checker for real Rust. On repository-level Rust tasks (C-to-Rust translation and new library APIs), it reduces non-compiling outputs and improves functional correctness vs post-generation compiler feedback. The abstract gives no numbers. — [Generative Compilation](https://arxiv.org/abs/2607.13921)
- AdaTrans (arXiv 2606.31706, June 2026, C-to-Rust): LLMs often fall back to `unsafe` blocks or raw pointers when the borrow checker rejects output. Raw compiler messages help satisfy syntax and ownership checks, but category-specific repair templates are needed for correct logic. Reported mean compile rate 95.51%, solve rate 81.09%, unsafe file rate 1.19%. Baseline c2rust compiles 96.15% but 100% of its files contain `unsafe`. — [AdaTrans](https://arxiv.org/html/2606.31706v1); numbers from [search snippet of the PDF](https://arxiv.org/pdf/2606.31706)
- SafeTrans (ReCode '26): six LLMs on 2,653 C programs. Iterative repair raises the best model (GPT-4o) from 54% to 80% success. Unrepaired output wraps most translated code in `unsafe`. — [SafeTrans PDF](https://www3.cs.stonybrook.edu/~mikepo/papers/safetrans.recode26.pdf); [arXiv 2505.10708](https://arxiv.org/pdf/2505.10708)
- EvoC2Rust (ICSE-SEIP '26): module-level on industrial projects, 92.25% compile success and 89.53% test pass. 98% code safety rate on Vivo-Bench. — [EvoC2Rust](https://arxiv.org/pdf/2508.04295)
- Two 2026 arXiv papers on agent-built projects claim that Rust's static checks give agents very rich feedback, and that precise ownership and lifetime errors give a concrete repair target. — [arXiv 2606.07448](https://arxiv.org/pdf/2606.07448); [arXiv 2604.11535](https://arxiv.org/pdf/2604.11535) (from search snippets)
- Large agent-driven Rust ports in 2026: Bun ported over 500,000 lines from Zig to Rust in 11 days with dozens of parallel Claude sessions. The GitHub Copilot runtime was rewritten into more than 800,000 lines of Rust. Azure RSL: over 100,000 lines in about six weeks. — [Vonng, "Go or Rust? Who Wins the AI Coding Meta", 9 Dec 2026](https://blog.vonng.com/en/ai/rust-go/) (secondary, cites Bun, GitHub, and Cheng Huang posts)
- Counter-view: spf13 argues that Rust refactors ripple through lifetimes and trait bounds, while Go's simpler type system keeps agents coherent longer. This is opinion, not measurement. — [spf13.com](https://spf13.com/p/go-the-agentic-language/)
- Armin Ronacher (9 Feb 2026) says heavy type inference hurts agents and reviewers, because "you now need an LSP" to know a type. He favors explicit types, effect markers, typed results instead of exceptions, local reasoning, and no macros. — [Ronacher, "A Language For Agents"](https://lucumr.pocoo.org/2026/2/9/a-language-for-agents/)
- MoonBit team (self-reported, no independent replication found): a sampler that checks type errors during generation improves compilation rates at about 3% speed cost. — [MoonBit AI blog](https://www.moonbitlang.com/blog/moonbit-ai)

### Inferences
- A strict static checker works as a cheap verifier in the agent loop. The large 2026 Rust ports and Rust's high SWE-bench Multilingual scores suggest that frontier agents now handle borrow checker errors well when the codebase is in a well-known language.
- The common failure under a strict checker is evasion (`unsafe`, raw pointers, needless clones), not giving up. A language that makes the safe path easy and the escape hatch visible or restricted could keep the feedback benefit and reduce evasion.
- Error message quality matters: AdaTrans needs category-specific repair templates beyond raw rustc messages. Diagnostics designed to be actionable for an LLM are a design lever.
- Ronacher's point on inference implies that annotations which are explicit and local (readable without an LSP) suit agents better than inferred or elided ones. This matches a "readable memory annotations" design goal.

### Gaps
- No controlled study compares agents on the same tasks in Rust vs a simpler ownership model (for example Hylo, Vale, Mojo origins). The effect of borrow-model complexity alone is not measured.
- The original 94% figure's exact scope (which models, which language) was not verified in the paper body.
- No study was found that measures whether passing the borrow checker reduces runtime bugs in agent code vs Go or C++.
- No numbers from the Generative Compilation paper body were read.

## Q3: How badly do low-resource and brand-new languages suffer, and what closes the gap?

### Takeaway
Brand-new languages suffer badly without help: zero-shot pass@1 drops to about 9% on average, mostly from syntax errors. Few-shot and docs give partial gains. Further pre-training and fine-tuning give larger gains. API-level knowledge gaps in a known language close almost fully with docs in context. No evidence shows that docs in context alone bring a new language to parity on hard tasks.

### Cited Findings
- "No Resource, No Benchmarks, No Problem?" (Giagnorio, Martin-Lopez, Bavota, arXiv 2606.16827, 15 June 2026): Gleam (about 2,900 repos) and MoonBit (about 400 repos) vs Racket (22,200) and Java (18.7M). Zero-shot pass@1 (GPT-4o, o3-mini, Qwen 2.5 Coder 32B, Qwen 3 32B): high-resource (Python, Java) average about 79%. Low-resource (R, Lua, Haskell, Julia, Racket) about 62%. No-resource (Gleam, MoonBit) about 9%. Best McEval-Hard score about 1%. — [arXiv 2606.16827](https://arxiv.org/html/2606.16827v1)
- Same paper: popularity alone does not explain performance. Lua scores higher than R despite fewer repos. — [arXiv 2606.16827](https://arxiv.org/html/2606.16827v1)
- Same paper, failure modes: for no-resource languages most failures are syntactic. About two-thirds for GPT-4o, about 90% for o3-mini on Gleam. For high and low-resource languages, syntactic errors are usually under 10% (Java about 30%). — [arXiv 2606.16827](https://arxiv.org/html/2606.16827v1)
- Same paper, techniques: few-shot beats RAG in most cases. GPT-4o on MoonBit HumanEval goes from 12.60% (zero-shot) to 25.97% (5-shot). Gains are smaller on hard tasks. Fine-tuned Qwen 3 32B on Gleam: 23.57% HumanEval, 37.32% MBPP, 3.88% McEval-Hard. Further pre-training is strongest: Qwen 2.5 Coder 32B reaches 41.62% MoonBit HumanEval and 25.86% MoonBit McEval-Hard. Pre-training plus "instruction transfer" reaches 26.08% (Gleam) and 32.60% (MoonBit) on McEval-Hard. Pre-training data: about 28M tokens Gleam, 14M MoonBit. — [arXiv 2606.16827](https://arxiv.org/html/2606.16827v1)
- Limits of that paper: no frontier 2026 models (no Opus 5.x, GPT-6.x), no agent loop with compiler feedback, function-level tasks only, translated benchmarks. — [arXiv 2606.16827](https://arxiv.org/html/2606.16827v1)
- Docs in context for a known language with new APIs: Mattt's Swift API eval (run 10 Nov 2026). Without docs: Opus 5.5 38.2%, GPT-6.1 Sol 33.3%. With Sosumi docs: Opus 5.5 98.4%, GPT-6.1 Sol 96.7%. — [sosumi.ai Swift API eval](https://github.com/NSHipster/sosumi.ai/tree/main/evals/swift-api), via [idvork.in](https://idvork.in/ai-coding-by-language)
- Ronacher (Feb 2026): "Zig seems underrepresented in the weights" but is workable "if you point the agent at the right documentation". He argues new languages can work if their value proposition is strong, because agents can port libraries cheaply. — [Ronacher, "A Language For Agents"](https://lucumr.pocoo.org/2026/2/9/a-language-for-agents/)
- MoonBit 1.0 (announced 24 Nov 2026, IDEA Shenzhen) is positioned as a language for AI agents. Packages grew from about 2,500 (Jan 2026) to 36,000, with about 3 million downloads in the latest month (company-reported via press). It ships an in-toolchain agent (MoonBit Pilot) and `moon doc` for AI symbol lookup. — [Pandaily](https://pandaily.com/idea-moonbit-1-0-programming-language-ai-agents); [MoonBit Pilot](https://www.moonbitlang.com/blog/intro-moonbit-pilot)
- MoonBit's design paper (LLM4Code 2024, background) states that LLM integration with emerging languages is a significant challenge for low-resource languages. — [MoonBit AI-friendly design paper](https://dl.acm.org/doi/pdf/10.1145/3643795.3648376)
- MultiPL-T (2023/2024, background): generates validated training data for Julia, Lua, OCaml, R, Racket by translating from Python. Fine-tuning on it improves low-resource performance. — [arXiv 2308.09895](https://arxiv.org/pdf/2308.09895)
- Bun's Zig-to-Rust port (500,000+ lines in 11 days) shows agents moving code from a less represented language to a better represented one. — [Vonng](https://blog.vonng.com/en/ai/rust-go/)

### Inferences
- The main barrier for a new language is syntax and idiom familiarity, not reasoning. Syntax that stays close to a well-known language (Go, Rust, TypeScript) should reduce the syntactic failure share. This is an inference from the failure-mode data, not a tested claim.
- An agent loop with a fast compiler and clear errors should fix many syntax errors that dominate zero-shot failures. The 2606.16827 study did not test this, so the size of the effect is unknown.
- The Swift result (38% to 98%) shows docs close API gaps when the base language is known. A whole new language is a harder case. Evidence for near-parity via context alone is missing.
- Language owners can influence training data: published corpora, permissively licensed examples, and docs indexed for retrieval. Further pre-training on about 14M to 28M tokens already gave large gains on open models. Frontier labs control whether this happens for their models.

### Gaps
- No study measures a frontier 2026 model in an agentic loop (compiler feedback, docs, skills, MCP) on a brand-new language vs Rust or Go.
- No benchmark numbers found for Zig, Mojo, Odin, Lean 4 programs, or OCaml in 2026 frontier models.
- No measurement found of llms.txt, skills files, or MCP doc servers for whole-language learning (only for APIs).
- MoonBit's AI-friendliness claims are self-reported.

## Q4: Does build and compile speed matter for agent iteration loops?

### Takeaway
Many practitioners claim fast builds and cached tests matter, and the economic argument is plausible, but no controlled study measures agent success or cost vs compile time. Benchmark data even shows Go (fast builds) doing worst on one issue benchmark. Speed seems to matter for cost and parallel throughput more than for final correctness.

### Cited Findings
- TypeScript 7.0 (released 8 July 2026) is the Go port of the TypeScript compiler. Microsoft reports 8x to 12x faster full builds. Opening a file with an error in the VS Code codebase drops from about 17.5 s to under 1.3 s. The announcement does not cite AI agents as a reason. — [TypeScript 7.0 announcement](https://devblogs.microsoft.com/typescript/announcing-typescript-7-0/); [InfoQ](https://infoq.com/news/2026/08/typescript-7-released/)
- Vonng (9 Dec 2026): a typical C extension compiles in a couple hundred ms. A clean Rust release build with LTO takes 10 to 20 minutes. A Go full rebuild takes a few seconds. He argues compile and link latency becomes a "compute-turnover metric" with many parallel agents. Rust's `check` is fast but `test` is slow. He gives no agent success or token data. — [Vonng](https://blog.vonng.com/en/ai/rust-go/)
- Bruin (2026): a Go agent loop of build about 1 to 2 s, then test about 1 to 3 s. — [getbruin.com](https://getbruin.com/blog/go-is-the-best-language-for-agents/)
- yage.ai (28 May 2026): Go test caching lets an agent rerun only affected tests in under a second. — [yage.ai](https://yage.ai/share/ai-language-choice-en-20260528.html)
- Ronacher (Feb 2026): Go's forbidden import cycles and cached test results make dependency-aware builds easy. He wants "one unambiguous command" that passes or fails. He also says slow Python interpreter startup slows the agent loop. — [Ronacher](https://lucumr.pocoo.org/2026/2/9/a-language-for-agents/); [idvork.in summary](https://idvork.in/ai-coding-by-language)
- arXiv 2604.11535 claims Rust incremental compilation keeps the agent loop fast enough. — [arXiv 2604.11535](https://arxiv.org/pdf/2604.11535) (search snippet only)
- MoonBit team says fast compilation supports short edit-run-check loops for agents. No compile time benchmarks published. — [MoonBit AI blog](https://www.moonbitlang.com/blog/moonbit-ai)
- Counter-evidence: on Claw-SWE-Bench, Go is the worst language for all 11 models, and Rust the best for 7 of 11. — [Claw-SWE-Bench](https://arxiv.org/html/2606.12344v2)
- An HN thread "A case for Go as the best language for AI agents" exists, with debate on Go simplicity vs Rust checks. — [Hacker News](https://news.ycombinator.com/item?id=47222270)

### Inferences
- In a single agent run, LLM inference time (tens of seconds per turn) often exceeds `cargo check` time on small crates. Build speed then matters most for full test runs, link steps, and large repos. This is an inference, not measured.
- Speed matters more with many parallel agents and for wall-clock cost, which matches the Bun port (dozens of parallel sessions) and Vonng's argument.
- A design that splits "fast check" (type and borrow check) from "slow optimize" gives agents fast feedback where it counts. Rust already does this with `cargo check`, so the edge for a new language is fast test builds and linking, not only fast checking.
- The data does not support "fast builds" as a main reason agents succeed. It supports "rich, fast, and deterministic feedback" as a combined goal.

### Gaps
- No controlled study measures agent success rate, token use, or cost as a function of compile or test latency.
- No published data on how often agents in Rust wait on builds vs inference.
- No evidence found that Microsoft chose Go for TypeScript 7 for agent reasons.
- The Claw-SWE-Bench Go result is unexplained, so it cannot be attributed to the language.
