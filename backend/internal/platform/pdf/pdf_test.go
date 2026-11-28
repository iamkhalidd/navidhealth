package pdf

import (
	"bytes"
	"regexp"
	"strconv"
	"strings"
	"testing"
)

func TestDoc(t *testing.T) {
	d := New("Ada's (test) record", "Navid · private")
	d.Title("Health record for Adaọbi Okonkwo")
	for i := range 120 {
		d.Heading("Section " + strconv.Itoa(i))
		d.Text("Paracetamol 1000 mg — twice a day for 5 days, with food. Cost ₦5,000. " + strings.Repeat("long ", 30))
	}
	d.Text(strings.Repeat("x", 400)) // one word wider than the page
	b := d.Bytes()
	if !bytes.HasPrefix(b, []byte("%PDF-1.4")) || !bytes.HasSuffix(b, []byte("%%EOF\n")) {
		t.Fatal("not a PDF")
	}
	if len(d.pages) < 5 {
		t.Fatalf("expected several pages, got %d", len(d.pages))
	}
	// Every xref offset must point at its object.
	m := regexp.MustCompile(`startxref\n(\d+)\n`).FindSubmatch(b)
	x, _ := strconv.Atoi(string(m[1]))
	rows := strings.Split(string(b[x:]), "\n")[3:]
	for i := range len(d.pages)*2 + 5 {
		off, _ := strconv.Atoi(rows[i][:10])
		want := strconv.Itoa(i+1) + " 0 obj"
		if !bytes.HasPrefix(b[off:], []byte(want)) {
			t.Fatalf("xref row %d points at %q", i+1, b[off:off+12])
		}
	}
	if !bytes.Contains(b, []byte(`(Health record for Adaobi Okonkwo)`)) {
		t.Fatal("accent not dropped")
	}
	if !bytes.Contains(b, []byte(`NGN 5,000`)) || !bytes.Contains(b, []byte(`\(test\)`)) {
		t.Fatal("naira or escaping wrong")
	}
	for _, p := range d.pages {
		for _, l := range p {
			if width(l.text, l.size, l.bold) > pageW-2*margin+0.01 {
				t.Fatalf("line too wide: %q", l.text)
			}
			if l.y < bottom {
				t.Fatalf("line below the margin: %q", l.text)
			}
		}
	}
}
