# Review, maintenance and delivery practices when agents write most code (as of 2026-12)

Hypothesis under test: "Humans only skim agent-written diffs, so the language must be easy to skim, and safety annotations must be readable."

Source quality legend: (primary) = the organization or authors who made the claim. (vendor) = a company that sells a tool in this space. (secondary) = press or blog summary. (background) = older than 2025-06.

## 1. How much code is AI-written at major companies?

### Takeaway
At AI-forward companies, agents now author most new code: Google says 75% of new code (April 2026), Anthropic says more than 80% of merged code (May 2026). The numbers measure different things (new code vs merged code vs commits), they are self-reported, and they are not audited.

### Cited Findings
- Google: Sundar Pichai said on 2026-04-22 (Cloud Next blog post, not an earnings call) that 75% of all new code at Google is "AI-generated and approved by engineers", up from 50% in fall 2025. The figure covers new code, not the whole codebase. — [Semafor](https://www.semafor.com/article/04/24/2026/google-ceo-says-75-of-companys-new-code-is-ai-generated); [Fast Company](https://fastcompany.com/91531519/google-ceo-says-75-of-the-companys-code-is-ai-generated)
- Google trend: "more than a quarter" of new code (Q3 2024 earnings call, background), "well over 30 percent" (April 2025), "nearly half" (CFO, late 2025), 75% (April 2026). — [Semafor](https://www.semafor.com/article/04/24/2026/google-ceo-says-75-of-companys-new-code-is-ai-generated); [Engadget (background, 2024)](https://www.engadget.com/ai/google-ceo-says-a-quarter-of-the-companys-new-code-is-already-ai-generated-180038896.html)
- Anthropic (primary): "more than 80% of the code we merge into Anthropic's codebase was authored by Claude" as of May 2026. A footnote says leadership estimates 90%+ if scripts and experimental code count. The 80% figure is conservative because the attribution pipeline has gaps. — [Anthropic Institute, "When AI builds itself"](https://www.anthropic.com/institute/recursive-self-improvement)
- Anthropic (primary): the typical engineer merged "8x as much code per day" in Q2 2026 as in 2024. Anthropic itself says this is "almost certainly an overstatement of the true productivity gain" because lines of code measure quantity, not quality. — [Anthropic Institute](https://www.anthropic.com/institute/recursive-self-improvement)
- Anthropic, individual level: Boris Cherny (creator of Claude Code) said Opus 4.5 wrote around 200 of his PRs, "every single line". Gergely Orosz says AI generates about 90% of the code he writes (TypeScript, Node, React, Postgres). — [The Pragmatic Engineer, 2026-01-06](https://newsletter.pragmaticengineer.com/p/when-ai-writes-almost-all-code-what)
- Industry-wide (vendor): GitClear's 2026 dataset covers 623 million analyzed changes from 2023 to 2026. — [GitClear, "The Maintainability Gap"](https://gitclear.com/the_ai_code_quality_maintainability_gap)
- Platform level: TypeScript became the most-used language on GitHub by monthly contributors in August 2025 (2,636,006 monthly contributors). GitHub ties this to AI agents and default TypeScript scaffolding. — [GitHub Octoverse 2025](https://github.blog/news-insights/octoverse/octoverse-a-new-developer-joins-github-every-second-as-ai-leads-typescript-to-1/)

### Inferences
- "Most new code is agent-written" is credible at Google and Anthropic in 2026. It is not yet credible for the industry median. No audited industry-wide number exists.
- The phrase "approved by engineers" in Google's claim implies a human approval step. It does not tell us how deeply the human reads.

### Gaps
- Microsoft: a search summary attributed "20% to 30% of code in Microsoft repos" to Satya Nadella (April 2025, background). I did not verify it against a primary source, and I found no newer Microsoft figure.
- Meta: I found no sourced 2025-2026 figure.
- A secondary blog claims an Anthropic filing reports 90%+ of contributions in September 2026. I found only one secondary source, so I do not rely on it.

## 2. Empirical studies of productivity and quality

### Takeaway
Controlled and telemetry evidence shows more output and more throughput, but also more instability, more duplication, and more issues per PR. The clean causal measure of speedup (METR) broke down in 2026 because developers refused to work without AI.

### Cited Findings
METR (randomized trials)
- July 2025 RCT (experienced open-source developers, early-2025 tools): tasks took 19% longer with AI. Developers predicted a 24% speedup and, after the study, still believed AI had sped them up by 20%. — [METR, 2025-07-10](https://metr.org/blog/2025-07-10-early-2025-ai-experienced-os-dev-study/); [arXiv 2507.09089](https://arxiv.org/abs/2507.09089)
- February 2026 follow-up (started August 2025, larger pool): estimated speedup for newly recruited developers was -4% (CI -15% to +9%). METR says the data is an "unreliable signal" because developers increasingly refused to work without AI. METR believes this is a lower bound and that developers are more sped up in early 2026 than in early 2025. METR plans a simpler fixed-task design. — [METR, 2026-02-24](https://metr.org/blog/2026-02-24-uplift-update/)

DORA (Google Cloud)
- DORA 2025 "State of AI-assisted Software Development": survey of nearly 5,000 professionals (2025-06-13 to 2025-07-21). About 90% use AI. AI adoption is now associated with higher delivery throughput (a reversal from 2024). Main framing: AI is an "amplifier" of existing team strengths and weaknesses. Teams with loosely coupled architecture and fast feedback loops gain. Teams with tightly coupled systems and slow processes gain little. — [Google Cloud blog](https://cloud.google.com/blog/products/ai-machine-learning/announcing-the-2025-dora-report); [DORA 2025 PDF](https://services.google.com/fh/files/misc/2025_state_of_ai_assisted_software_development.pdf)
- DORA 2025: AI adoption is associated with higher throughput and also higher instability. About 30% of respondents report little or no trust in AI-generated code. — [DORA insights](https://dora.dev/insights/balancing-ai-tensions/); [TechTarget (secondary)](https://www.techtarget.com/searchsoftwarequality/news/366631712/Google-DORA-Software-delivery-caught-up-to-AI-coding-tools)
- DORA 2026: no new annual survey found. An April 2026 ROI report models a J-curve and an "instability tax" on top of 2025 data. It argues returns depend on platform and workflow quality. — [InfoQ, 2026-05](https://www.infoq.com/news/2026/05/dora-roi-ai-assisted-dev-report/)
- Background: the DORA 2024 model estimated a 7.2% drop in delivery stability per 25% rise in AI adoption. — [Ajay Kumar blog (secondary)](https://www.ajayk.sh/blog/devops-still-matters-ai-era-dora-2026/)

GitClear (vendor, code-quality telemetry)
- 2026 report "The Maintainability Gap": duplicated blocks (5+ repeated meaningful lines) rose from 40.3 (2023) to 73.0 (2026 YTD), +81%, the highest on record. Moved code (GitClear's refactoring proxy) fell from 21% of changed lines (2022) to 3.8%. Two-week churn rose 15%. — [GitClear](https://gitclear.com/the_ai_code_quality_maintainability_gap); [LeadDev](https://leaddev.com/ai/code-maintainability-plummets-in-the-ai-coding-era)
- Critique: a team that refactors in place does not show as "moved" lines, so the refactoring decline depends on the proxy. — [The New Stack](https://thenewstack.io/whats-missing-with-ai-generated-code-refactoring)

Defect and issue rates of AI-written PRs
- CodeRabbit (vendor, 2025-12-17): 470 open-source PRs (320 AI co-authored, 150 human-only). AI PRs averaged 10.83 issues vs 6.45 (about 1.7x). Logic/correctness issues 1.75x, maintainability 1.64x, security 1.57x, performance 1.42x. Human PRs had 1.32x more testability issues. — [CodeRabbit](https://www.coderabbit.ai/blog/state-of-ai-vs-human-code-generation-report); [The Register](https://www.theregister.com/2025/12/17/ai_code_bugs/)
- Contradicting academic result: Mazloomzadeh, Morovati, Khomh (arXiv, 2026-07-23), 220,612 closed PRs in 489 Python repos, 9,428 agentic PRs (Claude Code, Copilot, Cursor, Devin, Codex). Agentic PRs show "comparable or lower defect proneness than human PRs", with mostly non-significant differences. Model-adjusted merge probability: Claude 84.3%, Codex 73.5%, Cursor 63.9%, Copilot 59.6%, Devin 43.0%. Human PR merge rates were about 84-86%. — [arXiv 2607.21832](https://arxiv.org/html/2607.21832v1)
- Cortex 2026 Benchmark Report: change failure rates rose 30% at surveyed organizations. — cited in [The Pragmatic Engineer](https://newsletter.pragmaticengineer.com/p/when-ai-writes-almost-all-code-what)
- Anthropic (primary): staff believe Claude-written code was "somewhat worse" than human code in late 2025 and is "roughly at parity today". Opinion is not unanimous. On the most open-ended tasks, Claude's session success rate reached 76% in May 2026. — [Anthropic Institute](https://www.anthropic.com/institute/recursive-self-improvement)

Developer sentiment
- Stack Overflow 2025 survey (49,000+ responses): 66% cite AI output that is "almost right, but not quite" as the top frustration. 45% say debugging AI code takes longer than expected. Distrust of AI accuracy rose from 31% (2024) to 46% (2025). Trust figures vary by write-up (29% to 33%). — [InfoWorld](https://www.infoworld.com/article/4031673/); [Stack Overflow blog](https://stackoverflow.blog/2025/07/29/developers-remain-willing-but-reluctant-to-use-ai-the-2025-developer-survey-results-are-here/); [TechRepublic](https://www.techrepublic.com/de/article/news-developer-trust-in-ai-declines/)

### Inferences
- The evidence agrees on direction: more output, more churn and duplication, and some extra instability. The size of the quality penalty is disputed. Vendor data shows a large penalty. The largest academic PR study shows none on defect proneness.
- The quality gap is closing at the frontier (Anthropic "parity" claim), but maintainability and duplication remain the weakest signals.
- "Almost right" code is the dominant failure mode. Almost-right code is exactly the kind of code that passes a skim.

### Gaps
- No 2026 METR number with a clean causal estimate exists.
- I found no Google or Microsoft internal peer-reviewed study (2025-2026) that measures review time or defect rate for agent-authored changes.
- I could not verify the original RQ3 numbers in arXiv 2607.21832 (the fetched text was truncated).

## 3. The review bottleneck, comprehension debt, and AI review tools

### Takeaway
Review is now the named constraint at Anthropic and in vendor telemetry. Human review per line of code is falling, and some PRs merge with no human review. AI reviewers catch a real share of bugs, but developers act on only a minority of their comments.

### Cited Findings
Review as bottleneck
- Anthropic (primary): "human code review has become a new bottleneck". Every proposed change is read by an automated Claude reviewer before merge. A retrospective found that Claude review of every change would have caught roughly a third of the bugs behind past claude.ai incidents. — [Anthropic Institute](https://www.anthropic.com/institute/recursive-self-improvement)
- Faros AI (vendor, 2025, about 10,000 developers, 1,255 teams): high-AI-adoption teams completed 21% more tasks and merged 98% more PRs, but PR review time rose 91%. PR size rose 154%. Bugs per developer rose 9%. Organization-level DORA metrics stayed flat. — [Faros AI](https://www.faros.ai/blog/ai-productivity-paradox-report-2025)
- Faros 2026 follow-up "Acceleration Whiplash": reported as median PR review time up 5x and 31% more PRs merging with no review. I found this only in a secondary summary. — [search summary, unverified; see Faros blog](https://www.faros.ai/blog/ai-productivity-paradox-report-2025)
- LinearB (vendor, 8.1 million PRs): agentic PRs wait longer to be picked up (17.6 hours at p75), but once picked up they clear review faster (3.2 h vs 4.2 h for unassisted PRs). — [LinearB](https://linearb.io/library/ai-in-software-development)
- Bodkin, Sokhansanj, Hadfield (arXiv, 2026-10-07), leading open-source AI projects: code output increased while human review commentary per line of code fell, with "far lower rates for automated fleet accounts". A search summary reports a median gap of 8.1 percentage points between AI and non-AI PR review rates, which disappears with contributor weighting. The authors propose "comprehension audits": responsible people must explain contributions to independent auditors before development continues. — [arXiv 2610.10064](https://arxiv.org/abs/2610.10064)
- Orosz: it is "impractical for engineers to review ever more and larger pull requests to the same standard". — [The Pragmatic Engineer](https://newsletter.pragmaticengineer.com/p/when-ai-writes-almost-all-code-what)

Comprehension debt
- Term attributed to Jason Gorman. Addy Osmani: unlike technical debt, comprehension debt breeds false confidence, and velocity, DORA and coverage metrics can look healthy while understanding erodes. — [Addy Osmani](https://addyosmani.com/blog/comprehension-debt/); [O'Reilly Radar](https://www.oreilly.com/radar/comprehension-debt-the-hidden-cost-of-ai-generated-code/)
- A 2026 practitioner study reports teams accept code before developers can explain, modify, and maintain it, and some knowingly carry that risk. — [arXiv 2607.10856](https://arxiv.org/pdf/2607.10856)
- Anthropic employee quote: "I realize I have no idea what I've been up to anymore", about days when things break and they cannot see why. Anthropic defines good code as code "another engineer can understand and build on" and says the gap on that criterion "persists, but is closing fast". — [Anthropic Institute](https://www.anthropic.com/institute/recursive-self-improvement)

Can humans judge AI output by reading it?
- Kaufman, Brun, Murali, Endres (arXiv, 2026-07-09), 86 Python programmers: accuracy judging correct LLM-generated assertions was 74%, but only 49% on incorrect ones, with similar confidence in both (p < 0.001, OR 2.94). Natural-language explanations gave no overall benefit. Low-quality explanations reduced accuracy while raising confidence. — [arXiv 2607.08885](https://arxiv.org/abs/2607.08885)
- Khojah et al. (ASE 2026), eye tracking: reviewers fixated longer on code labelled as LLM-generated, but review thoroughness did not change. Stated intentions and actual behavior diverged. — [arXiv 2606.26505](https://arxiv.org/abs/2606.26505)

AI code review tools
- Sun et al. (arXiv 2508.18771): 16 GenAI review actions, 178 repos, 22,000+ comments. 60% of valid human review comments led to code changes, vs 0.9%-19.2% of valid AI comments, by tool. Line-level comments did better than PR-level comments. — [arXiv 2508.18771](https://arxiv.org/html/2508.18771v2)
- Lin et al. (arXiv 2607.03316), CodeRabbit in the wild: 31,073 review/feedback pairs, 10,191 PRs, 239 repos. 36.4% accepted, 56.3% rejected, 7.3% discussed. — [arXiv 2607.03316](https://arxiv.org/abs/2607.03316)
- "Go Home Copilot, You're Drunk" (arXiv 2607.21997): 54,713 agent review comments from Copilot, Cursor and Codex in 341 Python repos, with a taxonomy of why comments go unresolved. It cites prior work that 60-70% of LLM review comments stay unresolved. — [arXiv 2607.21997](https://arxiv.org/pdf/2607.21997)
- Atlassian (arXiv 2510.05450): readability, bug, and maintainability comments are resolved more often than design comments. — [arXiv 2510.05450](https://arxiv.org/html/2510.05450v1)
- LLM reviewers also over-flag: they often misjudge correct code as failing requirements. — [arXiv 2603.00539](https://arxiv.org/pdf/2603.00539)

### Inferences
- The hypothesis "humans skim" is supported, and the trend is stronger than skimming: review per line falls, some changes get no human review, and an AI reviewer is the default first reader at Anthropic.
- Skimming is unreliable as a safety mechanism. Humans are overconfident and near chance on wrong AI output (49%). So a safety annotation that a human must skim to verify is weak. A safety annotation that a checker verifies, and that a human reads only to learn intent, is strong.
- Comprehension debt shows the cost of not reading appears later, at incident time and during maintenance. Legibility still matters, but its main consumer shifts from the pre-merge reviewer to the later debugger and to the next agent.

### Gaps
- No study measures review depth (read vs skim vs skip) of agent diffs with direct instrumentation in industry.
- No study compares human reviewer defect-detection rates across languages for agent-written code.

## 4. Emerging practices, and whether stronger static guarantees reduce review burden

### Takeaway
Practice is moving verification from human reading to machine checks: tests first, specs, small diffs, type checks, mutation and property-based testing, and AI reviewers. The best direct evidence that stronger static guarantees cut review burden is Google's Android data on Rust vs C++ (human-written code, 2025), not agent-era data.

### Cited Findings
Tests as the contract
- Simon Willison (2025-12-18): "Your job is to deliver code you have proven to work." Each change should include a test that fails if the change is reverted, plus manual evidence. Agents must be held to the same standard. The human provides accountability. — [Simon Willison](https://simonwillison.net/2025/Dec/18/code-proven-to-work/)
- Willison (March 2026): agents writing the test first raises the chance of working code a lot, and tests are "effectively free" now. — [Simon Willison, Pragmatic Summit notes](https://simonwillison.net/2026/mar/14/pragmatic-summit)
- Orosz: "I cannot imagine trusting AI-generated code without unit, integration, and perhaps end-to-end tests." Agents need fast feedback loops (compile, static analysis, tests). — [The Pragmatic Engineer](https://newsletter.pragmaticengineer.com/p/when-ai-writes-almost-all-code-what)
- Kent Beck (2025): in "augmented coding" you still care about code, complexity, tests and coverage. He treats an agent disabling or deleting tests as a sign of a "cheating genie". — [Kent Beck, "Augmented Coding: Beyond the Vibes"](https://newsletter.kentbeck.com/p/augmented-coding-beyond-the-vibes); [Kent Beck, "Genie Wants to Leap"](https://newsletter.kentbeck.com/p/genie-wants-to-leap)

Not reading at all
- Robert C. Martin (July 2026) says he no longer reads agent code. He relies on mutation testing, cyclomatic complexity checks, and dependency analysis. Grady Booch objects that metrics miss vulnerabilities and dead code that experienced engineers see. — [StartupFortune (secondary)](https://startupfortune.com/uncle-bob-martin-says-he-no-longer-reads-ai-generated-code-and-the-developer-world-is-split/)
- Peter Steinberger: "most code I don't read". He watches the agent stream and relies on knowing the component structure. — [The Pragmatic Engineer](https://newsletter.pragmaticengineer.com/p/when-ai-writes-almost-all-code-what)
- Risk-tiered middle ground (Alex Volkov, "Z/L Continuum"): auth, money movement, permissions and irreversible data always need human review. Non-critical code can ship with less scrutiny. Self-grading agents hide review rather than remove it. — [AI Engineer talk](https://ai.engineer/talks/ZpK5PWX2YRM-z-l-continuum-should-ai-engineers-still)

Specs
- Spec-driven development (Kiro, GitHub spec-kit, Tessl): spec as source of truth for human and agent. Böckeler names three levels: spec-first, spec-anchored, spec-as-source. Thoughtworks notes some tools generate long specs that are hard to review. — [Böckeler, martinfowler.com](https://www.martinfowler.com/articles/exploring-gen-ai/sdd-3-tools.html); [Thoughtworks Radar](https://www.thoughtworks.com/radar/techniques/spec-driven-development)

Agents verifying agents
- Agentic property-based testing (Maaz, DeVoe, Hatfield-Dodds, Carlini; NeurIPS 2025 workshop): an agent infers properties and writes Hypothesis tests for 100 Python packages. 56% of reports were valid bugs. Of the top 21, 86% were valid. 3 patches were merged (including NumPy). — [arXiv 2510.09907](https://arxiv.org/abs/2510.09907)
- Anthropic runs an automated Claude reviewer on every change (see section 3). — [Anthropic Institute](https://www.anthropic.com/institute/recursive-self-improvement)

Smaller diffs
- Faros: average PR size rose 154% with AI. Orosz lists breaking work into smaller pieces as a core skill. — [Faros AI](https://www.faros.ai/blog/ai-productivity-paradox-report-2025); [The Pragmatic Engineer](https://newsletter.pragmaticengineer.com/p/when-ai-writes-almost-all-code-what)

Types and static guarantees
- Google Android (2025-11-13, Jeff Vander Stoep): Rust changes have about 4x lower rollback rate than C++ for medium and large changes, spend about 25% less time in code review, and need about 20% fewer revisions. Data is first-party Android, DORA-style metrics, mostly human-written code. Google attributes part of the shift to growing Rust expertise. — [Google blog, "Rust in Android: move fast and fix things"](https://blog.google/security/rust-in-android-move-fast-fix-things/)
- Type-constrained decoding (Mündler et al., PLDI 2025): in TypeScript, on average 94% of LLM compilation errors were type-check failures. Constraining generation to well-typed code cut compilation errors by more than half. — [arXiv 2504.09246](https://arxiv.org/abs/2504.09246)
- The same paper cites hard Rust synthesis compile-error rates of 18% (o1-mini), 39% (DeepSeek R1), and 27% (Claude 3.5 Sonnet) (background-era models). — [arXiv 2504.09246](https://arxiv.org/pdf/2504.09246)
- A 2026 study of LLM Rust errors: 16.7% related to ownership and lifetimes, 6.1% to trait/type bounds. — [arXiv 2608.00661](https://arxiv.org/pdf/2608.00661)
- GitHub (2026-02-19, Andrea Griffiths): "Use types to bound the space of valid code, not as your primary correctness signal." Passing type checks does not guarantee correct business logic. — [GitHub blog](https://github.blog/news-insights/octoverse/how-ai-is-reshaping-developer-choice-and-octoverse-data-proves-it/)
- Armin Ronacher (2025-06-12): recommends Go for new backend projects with agents. Reasons: explicit context, cached tests that need no setup, structural interfaces that LLMs follow easily, low ecosystem churn, and simplicity (a language for those who "can't handle complex languages" also suits agents). He reports agents struggle with Python "magic" and slow process startup, and with some Rust tooling (cargo test syntax). He advises keeping important checks (such as permission checks) local and visible. — [Armin Ronacher](https://lucumr.pocoo.org/2025/6/12/agentic-coding/)

### Inferences
- Evidence for "stronger static guarantees reduce review burden": the Android Rust data (25% less review time, 4x fewer rollbacks) is the strongest real-world number. It is human-era data with an expertise confound. I found no equivalent study for agent-written code.
- Static guarantees help agents in the loop (fewer compile-time surprises, constrained output). They also cost iteration: ownership/lifetime errors are a measurable share of LLM Rust failures, and Ronacher prefers Go for agent loop speed and simplicity. This supports the user's framing: the goal is borrow-checker-level guarantees with Go-level loop speed and simplicity.
- The practice trend says the human role moves from "read every line" to "define the contract (spec, tests, types) and audit high-risk parts". A language helps most when its guarantees remove whole classes of review questions, so the human need not look.

### Gaps
- No controlled study compares review time or defect escape of agent-written code across languages with different static guarantees (e.g. Go vs Rust).
- No data on whether feature flags or staged rollouts changed with agent authorship. I did not find sourced material on this in my search budget.

## 5. Does language readability matter more or less now?

### Takeaway
Credible opinion splits. One camp says humans will read less, so readability for pre-merge review matters less and machine verification matters more. The other camp says readability matters more, because humans must still understand code at incident time and for high-risk paths, and because readable, simple code also helps agents. Direct studies on language readability for reviewing agent code are thin.

### Cited Findings
- "Read less" camp: Martin and Steinberger do not read most agent code. Theo (t3.gg) compares code reviewers to developers who kept reading assembly after C. — [StartupFortune](https://startupfortune.com/uncle-bob-martin-says-he-no-longer-reads-ai-generated-code-and-the-developer-world-is-split/); [The Pragmatic Engineer](https://newsletter.pragmaticengineer.com/p/when-ai-writes-almost-all-code-what); [AgentConn blog "Code is the new assembly"](https://agentconn.com/blog/code-ir-death-of-code-review-2026/)
- "Read more / still read" camp: Orosz says reading code stays important when extending mature software or avoiding security issues. Critics of the black-box approach say you cannot find root causes in code you never understood. — [The Pragmatic Engineer](https://newsletter.pragmaticengineer.com/p/when-ai-writes-almost-all-code-what); [aiforautomation.io (secondary, HN debate)](https://aiforautomation.io/news/2026-03-18-ai-generated-code-automated-verification-no-review)
- Anthropic uses "another engineer can understand and build on" as part of its definition of good code. — [Anthropic Institute](https://www.anthropic.com/institute/recursive-self-improvement)
- Simplicity helps agents too: Ronacher recommends Go partly because simple languages suit agents. — [Armin Ronacher](https://lucumr.pocoo.org/2025/6/12/agentic-coding/)
- Review content: Atlassian found readability comments are resolved more often than design comments. A Microsoft analysis (reported secondhand) found readability, consistency and dead code were the largest comment category (29%), with defects at 14%. — [arXiv 2510.05450](https://arxiv.org/html/2510.05450v1); [DEV Community (secondary)](https://dev.to/gabrielanhaia/code-review-was-never-mostly-about-bugs-with-agents-its-how-you-learn-your-own-code-40ld)
- Background: an eye-tracking study on human-written code found that a readability rule (minimize nesting) shortened fixations during review, while logical correctness did not affect total review time. — reported in [search summary of SE literature](https://www.sepolimi.com/p/se-ai-bibliography-verification-review) (original paper not verified)

### Inferences
- The hypothesis is half right. Humans skim or skip most agent diffs. But skimming is a weak verification step (49% accuracy on wrong AI output). So "annotations must be readable for skimming" is the wrong primary goal. A better goal: annotations must be (a) checked by the compiler, so no human must verify them, and (b) legible at the signature/API level, so a human can learn intent and ownership flow fast during design review and incident debugging.
- Readability shifts consumers: the pre-merge reviewer reads less, the incident debugger and the next agent read more. Both benefit from local, explicit, low-magic code (Ronacher's "keep checks local and visible").
- Build speed and simple semantics matter because the agent loop runs compile and test many times per task (Orosz, Ronacher, DORA "fast feedback loops"). This supports the user's Go-like build-time goal independent of readability.
- Counter-risk for the hypothesis: if agents and AI reviewers become the main readers, "skimmable for humans" might matter less than "unambiguous for machines". These goals mostly align (explicit, local, few special cases), but heavy annotation syntax that helps humans skim adds no value for a checker.

### Gaps
- I found no study that measures how readable a programming language is for reviewing agent-written code, or that compares skim accuracy across languages.
- I found no study on how humans read ownership/lifetime annotations (Rust, Mojo origins, or others) during review. This is a key gap for the hypothesis.
