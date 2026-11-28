// Package pdf writes simple text documents: headings, paragraphs, wrapped
// lines and page numbers, in the built-in Helvetica font. No images or
// tables; enough for data exports and visit summaries.
package pdf

import (
	"bytes"
	"fmt"
	"strings"
	"time"
	"unicode"

	"golang.org/x/text/unicode/norm"
)

const (
	pageW, pageH = 595.0, 842.0 // A4 in points
	margin       = 50.0
	bottom       = 60.0 // leaves room for the footer
)

type line struct {
	text string
	size float64
	bold bool
	grey bool
	y    float64
}

type Doc struct {
	title  string
	footer string
	pages  [][]line
	y      float64
}

// New starts a document. footer is printed small on every page with the page number.
func New(title, footer string) *Doc {
	d := &Doc{title: title, footer: footer}
	d.newPage()
	return d
}

func (d *Doc) newPage() {
	d.pages = append(d.pages, nil)
	d.y = pageH - margin
}

func (d *Doc) add(text string, size float64, bold, grey bool, before float64) {
	lead := size * 1.35
	if d.y-before-lead < bottom {
		d.newPage()
		before = 0
	}
	d.y -= before + lead
	p := len(d.pages) - 1
	d.pages[p] = append(d.pages[p], line{text: text, size: size, bold: bold, grey: grey, y: d.y})
}

func (d *Doc) wrapped(text string, size float64, bold, grey bool, before float64) {
	for i, ln := range wrap(clean(text), size, bold, pageW-2*margin) {
		if i > 0 {
			before = 0
		}
		d.add(ln, size, bold, grey, before)
	}
}

// Title is the large line at the top.
func (d *Doc) Title(text string) { d.wrapped(text, 18, true, false, 0) }

// Heading starts a section.
func (d *Doc) Heading(text string) {
	if d.y < bottom+80 { // keep a heading with what follows
		d.newPage()
	}
	d.wrapped(text, 13, true, false, 14)
}

// Sub is a bold line inside a section.
func (d *Doc) Sub(text string) { d.wrapped(text, 10.5, true, false, 6) }

// Text is a wrapped paragraph; newlines start new lines.
func (d *Doc) Text(text string) {
	for _, para := range strings.Split(text, "\n") {
		d.wrapped(para, 10, false, false, 0)
	}
}

// Note is a small grey line.
func (d *Doc) Note(text string) { d.wrapped(text, 8.5, false, true, 2) }

// Field is "Label: value", skipped when value is empty.
func (d *Doc) Field(label, value string) {
	if strings.TrimSpace(value) == "" {
		return
	}
	d.Text(label + ": " + value)
}

// Bytes renders the document.
func (d *Doc) Bytes() []byte {
	var b bytes.Buffer
	var offsets []int
	obj := func(body string) {
		offsets = append(offsets, b.Len())
		fmt.Fprintf(&b, "%d 0 obj\n%s\nendobj\n", len(offsets), body)
	}
	b.WriteString("%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")

	n := len(d.pages)
	// Objects: 1 catalog, 2 pages, 3 regular font, 4 bold font, 5 info,
	// then a content stream and a page for each page.
	kids := make([]string, n)
	for i := range n {
		kids[i] = fmt.Sprintf("%d 0 R", 7+2*i)
	}
	obj("<< /Type /Catalog /Pages 2 0 R >>")
	obj(fmt.Sprintf("<< /Type /Pages /Kids [%s] /Count %d >>", strings.Join(kids, " "), n))
	obj("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
	obj("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>")
	obj(fmt.Sprintf("<< /Title (%s) /Producer (Navid) /CreationDate (D:%s) >>",
		escape(clean(d.title)), time.Now().UTC().Format("20060102150405Z")))

	for i, lines := range d.pages {
		var c bytes.Buffer
		for _, l := range lines {
			font := "F1"
			if l.bold {
				font = "F2"
			}
			grey := "0 g"
			if l.grey {
				grey = "0.4 g"
			}
			fmt.Fprintf(&c, "BT %s /%s %.1f Tf %.1f %.1f Td (%s) Tj ET\n", grey, font, l.size, margin, l.y, escape(l.text))
		}
		foot := fmt.Sprintf("Page %d of %d", i+1, n)
		if d.footer != "" {
			foot = clean(d.footer) + "  |  " + foot
		}
		fmt.Fprintf(&c, "BT 0.4 g /F1 8 Tf %.1f 30 Td (%s) Tj ET\n", margin, escape(foot))
		obj(fmt.Sprintf("<< /Length %d >>\nstream\n%sendstream", c.Len(), c.String()))
		obj(fmt.Sprintf("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %.0f %.0f] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents %d 0 R >>",
			pageW, pageH, 6+2*i))
	}

	xref := b.Len()
	fmt.Fprintf(&b, "xref\n0 %d\n0000000000 65535 f \n", len(offsets)+1)
	for _, o := range offsets {
		fmt.Fprintf(&b, "%010d 00000 n \n", o)
	}
	fmt.Fprintf(&b, "trailer\n<< /Size %d /Root 1 0 R /Info 5 0 R >>\nstartxref\n%d\n", len(offsets)+1, xref)
	b.WriteString("%%EOF\n")
	return b.Bytes()
}

// clean turns text into what WinAnsi Helvetica can show: accents dropped
// (an underdot o becomes o), common punctuation mapped, anything else '?'.
func clean(s string) string {
	var out strings.Builder
	for _, r := range norm.NFD.String(s) {
		switch {
		case unicode.Is(unicode.Mn, r):
			continue
		case r == '\t':
			out.WriteString("    ")
		case r == '\r' || r == '\n':
			out.WriteByte(' ')
		case r < 32 || r == 127:
			continue
		case r < 127 || (r >= 160 && r <= 255):
			out.WriteRune(r)
		case r == '₦': // naira sign
			out.WriteString("NGN ")
		case r == '‘' || r == '’':
			out.WriteByte('\'')
		case r == '“' || r == '”':
			out.WriteByte('"')
		case r == '–' || r == '—':
			out.WriteByte('-')
		case r == '•':
			out.WriteRune('·')
		case r == '…':
			out.WriteString("...")
		default:
			out.WriteByte('?')
		}
	}
	return norm.NFC.String(out.String())
}

// escape writes a string for a PDF literal, one byte per character (WinAnsi).
func escape(s string) string {
	var b strings.Builder
	for _, r := range s {
		switch {
		case r == '(' || r == ')' || r == '\\':
			b.WriteByte('\\')
			b.WriteRune(r)
		case r < 128:
			b.WriteRune(r)
		case r <= 255:
			fmt.Fprintf(&b, "\\%03o", r)
		default:
			b.WriteByte('?')
		}
	}
	return b.String()
}

// Helvetica widths for ' ' to '~', per 1000 points of font size.
var widths = [95]int{
	278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278,
	556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278, 278, 584, 584, 584, 556,
	1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556, 833, 722, 778,
	667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 278, 278, 278, 469, 556,
	333, 556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500, 222, 833, 556, 556,
	556, 556, 333, 500, 278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584,
}

func width(s string, size float64, bold bool) float64 {
	w := 0
	for _, r := range s {
		if r >= 32 && r <= 126 {
			w += widths[r-32]
		} else {
			w += 556
		}
	}
	f := float64(w) * size / 1000
	if bold {
		f *= 1.08 // bold runs a little wider; err on the safe side
	}
	return f
}

func wrap(s string, size float64, bold bool, max float64) []string {
	words := strings.Fields(s)
	if len(words) == 0 {
		return []string{""}
	}
	var lines []string
	cur := ""
	for _, w := range words {
		for width(w, size, bold) > max { // a very long word: break it
			rs := []rune(w)
			cut := len(rs)
			for cut > 1 && width(string(rs[:cut]), size, bold) > max {
				cut--
			}
			if cur != "" {
				lines = append(lines, cur)
				cur = ""
			}
			lines = append(lines, string(rs[:cut]))
			w = string(rs[cut:])
		}
		try := w
		if cur != "" {
			try = cur + " " + w
		}
		if width(try, size, bold) > max && cur != "" {
			lines = append(lines, cur)
			cur = w
		} else {
			cur = try
		}
	}
	return append(lines, cur)
}
