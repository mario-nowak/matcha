// Builds three pages from the examples, notes.json and results.json: index.html with opinions, neutral.html without,
// and origins.html, which is neutral.html plus a column for Matcha with origins (origins.json).
// Usage: node build-page.mjs
import { existsSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const here = import.meta.dirname;
const read = (...parts) => readFileSync(join(here, ...parts), "utf8").trimEnd();
const notes = JSON.parse(read("notes.json"));
const results = JSON.parse(read("results.json"));
const originNotes = JSON.parse(read("origins.json"));
const escape = (text) => text.replace(/[&<>"]/g, (character) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[character]);
const formatNote = (text) => escape(text).replace(/`([^`]+)`/g, "<code>$1</code>");

const languages = [
    { id: "matcha", name: "Matcha", file: "matcha.mt", fixed: "matcha-fixed.mt", check: "check.mt", checkFixed: "check-fixed.mt" },
    { id: "rust", name: "Rust", file: "rust.rs", fixed: "rust-fixed.rs", check: "rust.rs", checkFixed: "rust-fixed.rs" },
    { id: "mojo", name: "Mojo", file: "mojo.mojo", fixed: "mojo-fixed.mojo", check: "mojo.mojo", checkFixed: "mojo-fixed.mojo" },
];
// No checker knows origins yet. The verdict of check.mt is a prediction, because its arrows say the same or nearly the same.
const origins = { id: "origins", name: "Origins", file: "origins.mt", fixed: "origins-fixed.mt", check: "check.mt", checkFixed: "check-fixed.mt" };
const path = String.raw`(?:new )?[\w.*]+(?:\[_\])?[\w.*]*`;
// Group 1: text to leave alone (comments, strings, characters). Group 2: notation that is only about memory.
const notation = {
    matcha: new RegExp(String.raw`(\/\/.*|"[^"\n]*"|'[^'\n]')|(\{ [\w.]+ -> [^}\n]*\}|-> ${path}(?:, ${path}(?![\w:]))*)`, "g"),
    origins: /(\/\/.*|"[^"\n]*"|'[^'\n]')|((?<=\w)\[(?:names|types|source|nodes|comments|place|arena\.\*|value\.\*)(?:, (?:names|types|source|nodes|comments))*\]|-> [\w.*]+(?:\[_\])?(?:, \w+\.[\w.*]+)*)/g,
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

const describe = ({ safe, planned }, language, result, name) => {
    if (language === "matcha" && planned && !result.accepted && safe) {
        return ["wait", "Not yet", "Safe, and meant to work. Today's checker still rejects it."];
    }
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
            // Without a file of its own, the code with origins is the same as the Matcha code.
            const isSame = language === origins && !existsSync(join(here, group, name, origins.file));
            const load = (wanted, check) => {
                const file = isSame ? wanted.replace("origins", "matcha") : wanted;
                if (!existsSync(join(here, group, name, file))) {
                    return null;
                }
                const code = read(group, name, file);

                return { ...formatCode(language.id, code), lines: code.split("\n").length, result: results[name][check] };
            };

            return { language, isSame, main: load(language.file, language.check), fixed: load(language.fixed, language.checkFixed) };
        });

        return { name, group, title: read(group, name, "title"), note, panels };
    }),
);
const badge = ([kind, label], language) => `<b class="${kind}${language === origins ? " predicted" : ""}">${label}</b>`;
const row = (item) =>
    `<tr><th scope="row"><a href="#${item.name}">${escape(item.title)}</a></th>${item.panels.map(({ language, main }) => `<td>${badge(describe(item.note, language.id, main.result, item.name), language)}</td>`).join("")}</tr>`;
// The signature that starts with the text, up to its body.
const getSignature = (code, start) => {
    const [, signature] = code.slice(code.indexOf(start)).match(/^([\s\S]*?)(?: = \{| \{|:)\n/) ?? [];

    return signature.replace(/\n    /g, "\n");
};
const getSignatureStart = (item, language) => (language === origins ? originNotes[item.name].signature : item.note.signature[languages.indexOf(language)]);
const signatures = (item, isNeutral) =>
    item.note.signature && !item.panels.some(({ isSame }) => isSame)
        ? `<div class="signatures"><h4>${isNeutral ? `One signature in all ${item.panels.length === 4 ? "four" : "three"}` : "The hardest signature"}</h4>${item.panels.map(({ language }) => `<p>${language.name}</p><pre><code>${formatCode(language.id, getSignature(read(item.group, item.name, language.file), getSignatureStart(item, language))).html}</code></pre>`).join("")}</div>`
        : "";
const getMessage = (item, language, { result }, verdict) => {
    if (language === origins) {
        const note = originNotes[item.name];

        return formatNote(note?.rejected ?? note?.message ?? "");
    }

    return escape(result.accepted ? verdict[2] : [verdict[2], result.message + (result.line && language.id !== "matcha" ? ` (line ${result.line})` : "")].filter(Boolean).join(" "));
};
const getTag = (item, { language, isSame }) => {
    if (language === origins) {
        return isSame ? '<span class="planned">same code as Matcha</span>' : "";
    }

    return language.id === "matcha" && item.note.planned ? '<span class="planned">new notation</span>' : "";
};
const card = (item, isNeutral) => `
<article id="${item.name}">
<header><h3>${escape(item.title)}</h3><p>${formatNote(isNeutral ? item.note.about : item.note.note)}</p>${item.note.best && !isNeutral ? `<p class="best">Reads best to me: <strong>${item.note.best}</strong></p>` : ""}</header>
${signatures(item, isNeutral)}
<div class="codes" tabindex="0" role="group" aria-label="Code in ${item.panels.length === 4 ? "Matcha, Matcha with origins" : "Matcha"}, Rust and Mojo">
${item.panels.map((panel) => {
    const { language, main, fixed } = panel;
    const verdict = describe(item.note, language.id, main.result, item.name);
    const message = getMessage(item, language, main, verdict);

    return `<section><h4>${language.name} ${badge(verdict, language)}${getTag(item, panel)}</h4><pre><code>${main.html}</code></pre>${message ? `<p class="message">${message}</p>` : ""}${fixed ? `<h4>With the fix ${badge(fixed.result?.accepted ? ["good", "Works"] : ["strict", "Rejected"], language)}</h4><pre><code>${fixed.html}</code></pre>` : ""}</section>`;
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
const originsExample = formatCode("origins", read("origins-example.mt")).html;
// `{{#opinion}}…{{/opinion}}` stays only in index.html. `{{#neutral|origins}}…{{/neutral|origins}}` stays in the two others, and so on.
const pages = [
    { file: "index.html", kind: "opinion", columns: languages },
    { file: "neutral.html", kind: "neutral", columns: languages },
    { file: "origins.html", kind: "origins", columns: [languages[0], origins, ...languages.slice(1)] },
];
for (const { file, kind, columns } of pages) {
    const isNeutral = kind !== "opinion";
    const [snippets, programs] = getGroups(columns);
    const fill = { COLUMN_COUNT: columns.length + 1, ORIGINS_EXAMPLE: originsExample, SNIPPET_ROWS: snippets.map(row).join("\n"), PROGRAM_ROWS: programs.map(row).join("\n"), BARS: getBars(programs), SNIPPETS: snippets.map((item) => card(item, isNeutral)).join("\n"), PROGRAMS: programs.map((item) => card(item, isNeutral)).join("\n") };
    const page = template.replace(/\{\{#([\w|]+)\}\}\n?([\s\S]*?)\{\{\/\1\}\}\n?/g, (_, kinds, content) => (kinds.split("|").includes(kind) ? content : ""));
    writeFileSync(join(here, file), page.replace(/\{\{(\w+)\}\}/g, (_, key) => fill[key]));
    if (kind === "origins") {
        for (const item of [...programs, ...snippets]) {
            console.log(item.name.padEnd(34), item.panels.map((panel) => `${panel.language.name} ${getSize(panel)} in ${panel.main.lines} lines`).join(" | "));
        }
    }
}
