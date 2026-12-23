// Builds two pages from the examples, notes.json and results.json: index.html with opinions, and neutral.html without.
// Usage: node build-page.mjs
import { existsSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const here = import.meta.dirname;
const read = (...parts) => readFileSync(join(here, ...parts), "utf8").trimEnd();
const notes = JSON.parse(read("notes.json"));
const results = JSON.parse(read("results.json"));
const escape = (text) => text.replace(/[&<>"]/g, (character) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[character]);
const formatNote = (text) => escape(text).replace(/`([^`]+)`/g, "<code>$1</code>");

const languages = [
    { id: "matcha", name: "Matcha", file: "matcha.mt", fixed: "matcha-fixed.mt", check: "check.mt", checkFixed: "check-fixed.mt" },
    { id: "rust", name: "Rust", file: "rust.rs", fixed: "rust-fixed.rs", check: "rust.rs", checkFixed: "rust-fixed.rs" },
    { id: "mojo", name: "Mojo", file: "mojo.mojo", fixed: "mojo-fixed.mojo", check: "mojo.mojo", checkFixed: "mojo-fixed.mojo" },
];
// Group 1: text to leave alone (comments, strings, characters). Group 2: notation that is only about memory.
const notation = {
    matcha: /(\/\/.*|"[^"\n]*"|'[^'\n]')|((?<=\w)\[(?:(?:new )?\w+\.\*|names|types|source|nodes|comments|place)(?:, (?:names|types|source|nodes|comments|\w+\.\*))*\]|-> (?:new )?[\w.*]+(?:\[_\])?(?:, \w+\.[\w.*]+)*)/g,
    rust: /(\/\/.*|"[^"\n]*"|b'(?:\\.|[^\\])')|(<'[^<>]*>|&'\w+|'\w+)/g,
    mojo: /(#.*|"[^"\n]*"|'[^'\n]*')|(\[\s*(?:\w+: (?:Imm|Mut)Origin(?:, )?)+\s*\]|ref\[[^\[\]\n]*(?:\[0\][^\[\]\n]*)?\]|\[(?:Self\.)?(?:origin|names|nodes|source|types)(?:, (?:Self\.)?(?:origin|comments|source|types|_))*\]|(?:ImmOrigin\()?origin_of\([^)]*\)\)?|, Self\.(?:origin|nodes)(?=\])|\.as_imm\(\))/g,
};
const count = { };
const formatCode = (language, code) => {
    let size = 0;
    let output = "";
    let last = 0;
    for (const match of code.matchAll(notation[language])) {
        output += escape(code.slice(last, match.index));
        output += match[1] ? `<i>${escape(match[1])}</i>` : `<mark>${escape(match[2])}</mark>`;
        size += match[2]?.replace(/\s/g, "").length ?? 0;
        last = match.index + match[0].length;
    }

    return { html: output + escape(code.slice(last)), size };
};

const describe = ({ safe }, language, result, name) => {
    if (result.accepted) {
        if (safe) {
            return ["good", "Works", ""];
        }

        return name.startsWith("16") ? ["good", "Works", "Frees the box on its own."] : ["miss", "Lets it through", "The mistake is not reported."];
    }

    return safe ? ["strict", "Rejected", "The program is safe."] : ["good", "Caught", ""];
};

const getGroups = (languages) => ["snippets", "programs"].map((group) =>
    readdirSync(join(here, group)).sort().map((name) => {
        const note = notes[name];
        const panels = languages.map((language) => {
            const load = (file, check) => {
                if (!existsSync(join(here, group, name, file))) {
                    return null;
                }
                const code = read(group, name, file);

                return { ...formatCode(language.id, code), lines: code.split("\n").length, result: results[name][check] };
            };

            return { language, main: load(language.file, language.check), fixed: load(language.fixed, language.checkFixed) };
        });

        return { name, group, title: read(group, name, "title"), note, panels };
    }),
);
const badge = ([kind, label]) => `<b class="${kind}">${label}</b>`;
const row = (item) =>
    `<tr><th scope="row"><a href="#${item.name}">${escape(item.title)}</a></th>${item.panels.map(({ language, main }) => `<td>${badge(describe(item.note, language.id, main.result, item.name))}</td>`).join("")}</tr>`;
// The signature that starts with the text, up to its body.
const getSignature = (code, start) => {
    const [, signature] = code.slice(code.indexOf(start)).match(/^([\s\S]*?)(?: = \{| \{|:)\n/) ?? [];

    return signature.replace(/\n    /g, "\n");
};
const getSignatureStart = (item, language) => item.note.signature[languages.indexOf(language)];
const signatures = (item, isNeutral) =>
    item.note.signature
        ? `<div class="signatures"><h4>${isNeutral ? "One signature in all three" : "The hardest signature"}</h4>${item.panels.map(({ language }) => `<p>${language.name}</p><pre><code>${formatCode(language.id, getSignature(read(item.group, item.name, language.file), getSignatureStart(item, language))).html}</code></pre>`).join("")}</div>`
        : "";
const getMessage = (item, language, { result }, verdict) => {
    return escape(result.accepted ? verdict[2] : [verdict[2], result.message + (result.line && language.id !== "matcha" ? ` (line ${result.line})` : "")].filter(Boolean).join(" "));
};
const card = (item, isNeutral) => `
<article id="${item.name}">
<header><h3>${escape(item.title)}</h3><p>${formatNote(isNeutral ? item.note.about : item.note.note)}</p>${item.note.best && !isNeutral ? `<p class="best">Reads best to me: <strong>${item.note.best}</strong></p>` : ""}</header>
${signatures(item, isNeutral)}
<div class="codes" tabindex="0" role="group" aria-label="Code in Matcha, Rust and Mojo">
${item.panels.map((panel) => {
    const { language, main, fixed } = panel;
    const verdict = describe(item.note, language.id, main.result, item.name);
    const message = getMessage(item, language, main, verdict);

    return `<section><h4>${language.name} ${badge(verdict)}</h4><pre><code>${main.html}</code></pre>${message ? `<p class="message">${message}</p>` : ""}${fixed ? `<h4>With the fix ${badge(fixed.result?.accepted ? ["good", "Works"] : ["strict", "Rejected"])}</h4><pre><code>${fixed.html}</code></pre>` : ""}</section>`;
}).join("\n")}
</div>
</article>`;
// For the comparison of size, the version that compiles counts.
const getSize = ({ main, fixed }) => (main.result.accepted || !fixed ? main : fixed).size;
const getBars = (programs) => {
    const largest = Math.max(...programs.flatMap((item) => item.panels.map(getSize)));

    return programs.map((item) => `<div class="bars"><h3><a href="#${item.name}">${escape(item.title)}</a></h3>${item.panels.map((panel) => `<p><span>${panel.language.name}</span><i style="width:${((getSize(panel) / largest) * 72).toFixed(1)}%"></i><b>${getSize(panel)}</b></p>`).join("")}</div>`).join("");
};
const template = read("page-template.html");
const notationExample = formatCode("matcha", read("notation-example.mt")).html;
// `{{#opinion}}…{{/opinion}}` stays only in index.html, and `{{#neutral}}…{{/neutral}}` only in neutral.html.
const [snippets, programs] = getGroups(languages);
for (const { file, kind } of [{ file: "index.html", kind: "opinion" }, { file: "neutral.html", kind: "neutral" }]) {
    const isNeutral = kind === "neutral";
    const fill = { NOTATION_EXAMPLE: notationExample, SNIPPET_ROWS: snippets.map(row).join("\n"), PROGRAM_ROWS: programs.map(row).join("\n"), BARS: getBars(programs), SNIPPETS: snippets.map((item) => card(item, isNeutral)).join("\n"), PROGRAMS: programs.map((item) => card(item, isNeutral)).join("\n") };
    const page = template.replace(/\{\{#(\w+)\}\}\n?([\s\S]*?)\{\{\/\1\}\}\n?/g, (_, wanted, content) => (wanted === kind ? content : ""));
    writeFileSync(join(here, file), page.replace(/\{\{(\w+)\}\}/g, (_, key) => fill[key]));
}
for (const item of [...programs, ...snippets]) {
    console.log(item.name.padEnd(34), item.panels.map((panel) => `${panel.language.name} ${getSize(panel)} in ${panel.main.lines} lines`).join(" | "));
}
