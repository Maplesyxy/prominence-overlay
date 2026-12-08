// Discord-flavoured markdown for bubbles: **bold**, *italic*, __underline__, ~~strike~~, `code`, ``` blocks,
// [links](url), bare links, - lists, # headings, -# subtext, > quotes, ||spoilers||. Escapes first, so the only HTML
// that comes out is what's built here.
(function () {
  const esc = s => s.replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  const safeUrl = u => /^https?:\/\//i.test(u) ? u : null;

  function inline(src) {
    const codes = [];
    let s = src.replace(/`([^`\n]+)`/g, (_, c) => { codes.push(c); return `\u0000${codes.length - 1}\u0000`; });
    s = esc(s);
    s = s.replace(/\[([^\]\n]+)\]\((https?:\/\/[^\s)]+)\)/g, (_, t, u) => `<a href="${u}" data-href="${u}">${t}</a>`);
    s = s.replace(/(^|[\s(])(https?:\/\/[^\s<)]+[^\s<).,!?:;'"])/g, (_, p, u) => `${p}<a href="${u}" data-href="${u}">${u.replace(/^https?:\/\//, "")}</a>`);
    s = s.replace(/\*\*([^*]+)\*\*/g, "<b>$1</b>")
         .replace(/__([^_]+)__/g, "<u>$1</u>")
         .replace(/(^|[^*\w])\*([^*\n]+)\*(?!\w)/g, "$1<i>$2</i>")
         .replace(/(^|[^_\w])_([^_\n]+)_(?!\w)/g, "$1<i>$2</i>")
         .replace(/~~([^~]+)~~/g, "<s>$1</s>")
         .replace(/\|\|([^|]+)\|\|/g, '<span class="spoiler" tabindex="0">$1</span>');
    return s.replace(/\u0000(\d+)\u0000/g, (_, i) => `<code>${esc(codes[+i])}</code>`);
  }

  function render(text) {
    const out = [];
    const lines = (text || "").replace(/\r/g, "").split("\n");
    let list = null, quote = [];
    const flushList = () => { if (list) { out.push(`<${list.tag}>${list.items.map(i => `<li>${i}</li>`).join("")}</${list.tag}>`); list = null; } };
    const flushQuote = () => { if (quote.length) { out.push(`<blockquote>${quote.join("<br>")}</blockquote>`); quote = []; } };
    for (let i = 0; i < lines.length; i++) {
      const l = lines[i];
      if (l.startsWith("```")) {
        flushList(); flushQuote();
        const rest = l.slice(3), body = [];
        if (rest.trim() && !/^\w+$/.test(rest.trim())) body.push(rest.replace(/```\s*$/, ""));
        let j = i + 1;
        if (!(rest.trim().endsWith("```") && rest.trim().length > 3)) {
          for (; j < lines.length && !lines[j].startsWith("```"); j++) body.push(lines[j]);
        } else j = i;
        out.push(`<pre><code>${esc(body.join("\n"))}</code></pre>`);
        i = j;
        continue;
      }
      let m;
      if ((m = l.match(/^>\s?(.*)$/))) { flushList(); quote.push(inline(m[1])); continue; }
      flushQuote();
      if ((m = l.match(/^\s*[-*•]\s+(.*)$/)) && !l.startsWith("-#")) {
        if (!list || list.tag !== "ul") { flushList(); list = { tag: "ul", items: [] }; }
        list.items.push(inline(m[1])); continue;
      }
      if ((m = l.match(/^\s*\d+[.)]\s+(.*)$/))) {
        if (!list || list.tag !== "ol") { flushList(); list = { tag: "ol", items: [] }; }
        list.items.push(inline(m[1])); continue;
      }
      flushList();
      if ((m = l.match(/^-#\s+(.*)$/))) { out.push(`<p class="sub">${inline(m[1])}</p>`); continue; }
      if ((m = l.match(/^(#{1,3})\s+(.*)$/))) { out.push(`<p class="h h${m[1].length}">${inline(m[2])}</p>`); continue; }
      if (!l.trim()) { out.push('<p class="gap"></p>'); continue; }
      out.push(`<p>${inline(l)}</p>`);
    }
    flushList(); flushQuote();
    return out.join("");
  }

  window.Markdown = { render, esc };
})();
