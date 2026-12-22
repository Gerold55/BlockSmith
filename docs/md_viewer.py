from pathlib import Path
import re
import tkinter as tk
from tkinter import filedialog, messagebox, scrolledtext


THEMES = {
    "light": {
        "chrome_bg": "#f3f4f6",
        "btn_bg": "#2563eb",
        "btn_fg": "#ffffff",
        "btn_active": "#1d4ed8",
        "sec_btn_bg": "#e5e7eb",
        "sec_btn_fg": "#111827",
        "border": "#d1d5db",
        "text_bg": "#ffffff",
        "text_fg": "#1f2328",
        "muted_fg": "#57606a",
        "heading_border": "#0969da",
        "inline_code_bg": "#eff1f3",
        "inline_code_fg": "#0550ae",
        "codeblock_bg": "#f6f8fa",
        "codeblock_fg": "#1f2328",
        "quote_border": "#6366f1",
        "quote_bg": "#f8fafc",
        "rule_fg": "#d0d7de",
    },
    "dark": {
        "chrome_bg": "#161b22",
        "btn_bg": "#2f81f7",
        "btn_fg": "#ffffff",
        "btn_active": "#1f6feb",
        "sec_btn_bg": "#21262d",
        "sec_btn_fg": "#e6edf3",
        "border": "#30363d",
        "text_bg": "#0d1117",
        "text_fg": "#e6edf3",
        "muted_fg": "#8b949e",
        "heading_border": "#58a6ff",
        "inline_code_bg": "#1f242c",
        "inline_code_fg": "#79c0ff",
        "codeblock_bg": "#161b22",
        "codeblock_fg": "#e6edf3",
        "quote_border": "#8b5cf6",
        "quote_bg": "#161b22",
        "rule_fg": "#30363d",
    },
}


class MarkdownViewer:
    def __init__(self, root: tk.Tk) -> None:
        self.root = root
        self.root.title("Markdown Viewer")
        self.root.geometry("960x700")
        self.theme_name = "light"
        self.current_markdown: str | None = None

        self._build_ui()
        self.apply_theme(self.theme_name)

    def _build_ui(self) -> None:
        self.top_bar = tk.Frame(self.root, padx=12, pady=8)
        self.top_bar.pack(fill=tk.X)

        self.open_btn = tk.Button(
            self.top_bar,
            text="Open .md File",
            command=self.open_file,
            relief=tk.FLAT,
            padx=12,
            pady=5,
            font=("Segoe UI", 10, "bold"),
            cursor="hand2",
        )
        self.open_btn.pack(side=tk.LEFT)

        self.theme_btn = tk.Button(
            self.top_bar,
            text="Dark Mode",
            command=self.toggle_theme,
            relief=tk.FLAT,
            padx=10,
            pady=5,
            font=("Segoe UI", 10),
            cursor="hand2",
        )
        self.theme_btn.pack(side=tk.RIGHT)

        self.file_label = tk.Label(
            self.top_bar,
            text="No file opened",
            anchor="w",
            padx=12,
            font=("Segoe UI", 10),
        )
        self.file_label.pack(side=tk.LEFT, fill=tk.X, expand=True)

        self.divider = tk.Frame(self.root, height=1)
        self.divider.pack(fill=tk.X)

        self.text = scrolledtext.ScrolledText(
            self.root,
            wrap=tk.WORD,
            padx=28,
            pady=20,
            relief=tk.FLAT,
            borderwidth=0,
            highlightthickness=0,
            spacing2=4,
        )
        self.text.pack(fill=tk.BOTH, expand=True)
        self.text.config(state=tk.DISABLED)

    def apply_theme(self, name: str) -> None:
        self.theme_name = name
        t = THEMES[name]

        self.root.configure(bg=t["chrome_bg"])
        self.top_bar.configure(bg=t["chrome_bg"])
        self.divider.configure(bg=t["border"])
        self.file_label.configure(bg=t["chrome_bg"], fg=t["muted_fg"])
        self.open_btn.configure(
            bg=t["btn_bg"],
            fg=t["btn_fg"],
            activebackground=t["btn_active"],
            activeforeground=t["btn_fg"],
        )
        self.theme_btn.configure(
            bg=t["sec_btn_bg"],
            fg=t["sec_btn_fg"],
            activebackground=t["border"],
            activeforeground=t["sec_btn_fg"],
            text="Light Mode" if name == "dark" else "Dark Mode",
        )

        self.text.configure(
            bg=t["text_bg"],
            fg=t["text_fg"],
            insertbackground=t["text_fg"],
            font=("Segoe UI", 11),
        )
        self._configure_tags(t)

        if self.current_markdown is not None:
            self.render_markdown(self.current_markdown)

    def _configure_tags(self, t: dict[str, str]) -> None:
        self.text.tag_configure(
            "h1",
            font=("Segoe UI", 23, "bold"),
            foreground=t["heading_border"],
            spacing1=14,
            spacing3=8,
        )
        self.text.tag_configure(
            "h2",
            font=("Segoe UI", 18, "bold"),
            spacing1=12,
            spacing3=6,
        )
        self.text.tag_configure(
            "h3",
            font=("Segoe UI", 14, "bold"),
            spacing1=10,
            spacing3=4,
        )
        self.text.tag_configure("bold", font=("Segoe UI", 11, "bold"))
        self.text.tag_configure("italic", font=("Segoe UI", 11, "italic"))
        self.text.tag_configure("strike", font=("Segoe UI", 11, "overstrike"), foreground=t["muted_fg"])
        self.text.tag_configure(
            "code",
            font=("Consolas", 10),
            background=t["inline_code_bg"],
            foreground=t["inline_code_fg"],
        )
        self.text.tag_configure(
            "codeblock",
            font=("Consolas", 10),
            background=t["codeblock_bg"],
            foreground=t["codeblock_fg"],
            lmargin1=18,
            lmargin2=18,
            rmargin=18,
            spacing1=8,
            spacing3=8,
        )
        self.text.tag_configure(
            "bullet",
            lmargin1=24,
            lmargin2=40,
            spacing1=2,
            spacing3=2,
        )
        self.text.tag_configure(
            "quote",
            foreground=t["muted_fg"],
            background=t["quote_bg"],
            lmargin1=16,
            lmargin2=16,
            rmargin=16,
            spacing1=4,
            spacing3=4,
        )
        self.text.tag_configure(
            "hr",
            foreground=t["rule_fg"],
            justify="center",
            spacing1=8,
            spacing3=8,
        )

    def toggle_theme(self) -> None:
        self.apply_theme("dark" if self.theme_name == "light" else "light")

    def open_file(self) -> None:
        file_path = filedialog.askopenfilename(
            parent=self.root,
            title="Select a Markdown file",
            filetypes=[("Markdown files", "*.md *.markdown"), ("All files", "*.*")],
        )
        if not file_path:
            return

        path = Path(file_path)
        try:
            content = path.read_text(encoding="utf-8-sig")
        except Exception as exc:
            messagebox.showerror("Error", f"Could not read file:\n{exc}", parent=self.root)
            return

        self.current_markdown = content
        self.render_markdown(content)
        self.file_label.config(text=str(path))
        self.root.title(f"Markdown Viewer - {path.name}")

    def render_markdown(self, md_text: str) -> None:
        self.text.config(state=tk.NORMAL)
        self.text.delete("1.0", tk.END)

        in_code_block = False
        code_lines: list[str] = []

        for raw_line in md_text.splitlines():
            line = raw_line.rstrip("\r")

            if line.strip().startswith("```"):
                if not in_code_block:
                    in_code_block = True
                    code_lines = []
                else:
                    block_text = "\n".join(code_lines) + "\n"
                    self.text.insert(tk.END, block_text, "codeblock")
                    in_code_block = False
                    code_lines = []
                continue

            if in_code_block:
                code_lines.append(line)
                continue

            if re.match(r"^\s*([-*_])\s*\1\s*\1[\s\1]*$", line):
                self.text.insert(tk.END, "─" * 48 + "\n", "hr")
            elif line.startswith("### "):
                self._insert_inline(line[4:] + "\n", base_tag="h3")
            elif line.startswith("## "):
                self._insert_inline(line[3:] + "\n", base_tag="h2")
            elif line.startswith("# "):
                self._insert_inline(line[2:] + "\n", base_tag="h1")
            elif re.match(r"^\s*[-*+]\s+", line):
                bullet_body = re.sub(r"^\s*[-*+]\s+", "•  ", line)
                self._insert_inline(bullet_body + "\n", base_tag="bullet")
            elif re.match(r"^\s*\d+\.\s+", line):
                num_body = re.sub(r"^\s*(\d+)\.\s+", r"\1.  ", line)
                self._insert_inline(num_body + "\n", base_tag="bullet")
            elif line.startswith("> "):
                self._insert_inline("▌ " + line[2:] + "\n", base_tag="quote")
            else:
                self._insert_inline(line + "\n")

        if in_code_block and code_lines:
            self.text.insert(tk.END, "\n".join(code_lines) + "\n", "codeblock")

        self.text.config(state=tk.DISABLED)

    def _insert_inline(self, text: str, base_tag: str | None = None) -> None:
        token_pattern = re.compile(r"(`[^`]+`|\*\*[^*]+\*\*|~~[^~]+~~|\*[^*\n]+\*)")
        pos = 0
        for match in token_pattern.finditer(text):
            if match.start() > pos:
                chunk = text[pos : match.start()]
                self.text.insert(tk.END, chunk, (base_tag,) if base_tag else ())

            token = match.group(0)
            if token.startswith("`") and token.endswith("`"):
                tags = ("code",) if not base_tag else (base_tag, "code")
                self.text.insert(tk.END, token[1:-1], tags)
            elif token.startswith("**") and token.endswith("**"):
                tags = ("bold",) if not base_tag else (base_tag, "bold")
                self.text.insert(tk.END, token[2:-2], tags)
            elif token.startswith("~~") and token.endswith("~~"):
                tags = ("strike",) if not base_tag else (base_tag, "strike")
                self.text.insert(tk.END, token[2:-2], tags)
            elif token.startswith("*") and token.endswith("*"):
                tags = ("italic",) if not base_tag else (base_tag, "italic")
                self.text.insert(tk.END, token[1:-1], tags)

            pos = match.end()

        if pos < len(text):
            chunk = text[pos:]
            self.text.insert(tk.END, chunk, (base_tag,) if base_tag else ())


if __name__ == "__main__":
    root = tk.Tk()
    app = MarkdownViewer(root)
    root.mainloop()