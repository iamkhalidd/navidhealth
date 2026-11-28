package privacy

import (
	"crypto/sha1"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"strings"
	"time"

	"github.com/navid/backend/internal/platform/pdf"
)

func day(t time.Time) string     { return t.In(lagos).Format("2 Jan 2006") }
func dayTime(t time.Time) string { return t.In(lagos).Format("2 Jan 2006, 15:04") }

func str(p *string) string {
	if p == nil {
		return ""
	}
	return *p
}

func yesNo(b bool) string {
	if b {
		return "Yes"
	}
	return "No"
}

func naira(kobo int64) string {
	n := kobo / 100
	s := fmt.Sprintf("%d", n)
	var out []byte
	for i, c := range []byte(s) {
		if i > 0 && (len(s)-i)%3 == 0 {
			out = append(out, ',')
		}
		out = append(out, c)
	}
	if k := kobo % 100; k != 0 {
		return fmt.Sprintf("NGN %s.%02d", out, k)
	}
	return "NGN " + string(out)
}

var vitalNames = map[string]string{"bp": "Blood pressure", "pulse": "Pulse", "weight": "Weight", "glucose": "Blood sugar", "temp": "Temperature"}

func vitalText(v vital) string {
	if v.Kind == "bp" && v.Value2 != nil {
		return fmt.Sprintf("%g/%g %s", v.Value, *v.Value2, v.Unit)
	}
	return fmt.Sprintf("%g %s", v.Value, v.Unit)
}

// renderPDF lays the record out for a person to read.
func renderPDF(r *Record) []byte {
	d := pdf.New("Navid health record "+r.NavidID, "Navid health record "+r.NavidID+" · private, keep it safe")
	d.Title("Health record")
	d.Note("Made " + dayTime(r.MadeAt) + " (Lagos time). This copy is private. Anyone who has it can read your health details.")

	d.Heading("About you")
	d.Field("Name", r.Name)
	d.Field("Navid ID", r.NavidID)
	if r.BirthDate != nil {
		d.Field("Date of birth", day(*r.BirthDate))
	}
	d.Field("Sex", str(r.Sex))
	d.Field("Blood group", str(r.BloodGroup))
	d.Field("Phone", str(r.Phone))

	d.Heading("Allergies")
	if len(r.Allergies) == 0 {
		d.Text("None recorded.")
	}
	for _, a := range r.Allergies {
		line := a.Substance
		if a.Reaction != nil {
			line += ": " + *a.Reaction
		}
		by := "you"
		if a.ByDoctor {
			by = "a doctor"
		}
		d.Text(line)
		d.Note("Added by " + by + " on " + day(a.At))
	}

	d.Heading("Health conditions")
	if len(r.Conditions) == 0 {
		d.Text("None recorded.")
	}
	for _, c := range r.Conditions {
		line := c.Name
		if c.ICD10 != nil {
			line += " (ICD-10 " + *c.ICD10 + ")"
		}
		if c.Since != nil {
			line += ", since " + day(*c.Since)
		}
		d.Text(line)
	}

	d.Heading("Readings")
	if len(r.Vitals) == 0 {
		d.Text("None recorded.")
	}
	for _, v := range r.Vitals {
		d.Text(dayTime(v.At) + "  " + vitalNames[v.Kind] + ": " + vitalText(v))
	}

	d.Heading("Visits")
	if len(r.Visits) == 0 {
		d.Text("No visits yet.")
	}
	for _, v := range r.Visits {
		d.Sub(dayTime(v.Start) + " · " + v.Doctor + ", " + v.Specialty)
		d.Text("Type: " + v.Mode + " · Status: " + strings.ReplaceAll(v.Status, "_", " "))
		d.Field("Reason", v.Reason)
		if n := v.Note; n != nil {
			d.Field("What you told the doctor", n.Subjective)
			d.Field("What the doctor found", n.Objective)
			d.Field("Assessment", n.Assessment)
			if len(n.ICD10) > 0 {
				d.Field("Diagnosis codes (ICD-10)", strings.Join(n.ICD10, ", "))
			}
			d.Field("Plan", n.Plan)
			for _, a := range n.Advice {
				d.Text("· " + a)
			}
			d.Field("Follow-up", str(n.FollowUp))
			d.Field("Get help at once if", str(n.WarningSigns))
			d.Note("Note signed " + dayTime(n.SignedAt))
		}
	}

	d.Heading("Prescriptions")
	if len(r.Prescriptions) == 0 {
		d.Text("None yet.")
	}
	for _, rx := range r.Prescriptions {
		d.Sub(day(rx.SignedAt) + " · " + rx.Code + " · " + rx.Doctor)
		for _, it := range rx.Items {
			line := fmt.Sprintf("%s %s, %s for %d days (%s)", it.Drug, it.Dose, it.Frequency, it.Days, it.Quantity)
			if it.Instructions != nil {
				line += ". " + *it.Instructions
			}
			d.Text("· " + line)
		}
		d.Note("Status: " + rx.Status + " · valid until " + day(rx.ValidUntil))
	}

	d.Heading("Lab tests")
	if len(r.Labs) == 0 {
		d.Text("None yet.")
	}
	for _, o := range r.Labs {
		d.Sub(day(o.At) + " · " + o.Code + " · " + o.Lab)
		d.Text("Tests: " + strings.Join(o.Tests, ", "))
		d.Note("Ordered by " + o.Doctor)
		if res := o.Result; res != nil {
			d.Field("Result", str(res.Summary))
			d.Field("Doctor's comment", str(res.Comment))
			if res.Abnormal {
				d.Text("Marked outside the normal range.")
			}
			d.Note("Released " + dayTime(res.ReleasedAt))
		} else {
			d.Note("No result released yet.")
		}
	}

	d.Heading("Consent choices")
	if len(r.Consents) == 0 {
		d.Text("None given yet.")
	}
	for _, c := range r.Consents {
		d.Text(fmt.Sprintf("%s (version %s): record visits %s, AI notes %s, share with my GP %s, help research %s",
			day(c.At), c.Version, yesNo(c.RecordConsults), yesNo(c.AINotes), yesNo(c.ShareGP), yesNo(c.HelpResearch)))
	}

	d.Heading("Payments")
	if len(r.Payments) == 0 {
		d.Text("None.")
	}
	for _, p := range r.Payments {
		d.Text(day(p.At) + " · " + p.Reference + " · " + naira(p.AmountKobo) + " by " + p.Method + " · " + strings.ReplaceAll(p.Status, "_", " "))
	}

	d.Heading("Messages")
	if len(r.Messages) == 0 {
		d.Text("None.")
	}
	if len(r.Messages) == maxExportMessages {
		d.Note(fmt.Sprintf("Only the latest %d messages are shown.", maxExportMessages))
	}
	for _, m := range r.Messages {
		d.Note(dayTime(m.At) + " · " + m.From)
		d.Text(m.Body)
	}

	d.Heading("Who opened this record")
	if len(r.Access) == 0 {
		d.Text("Nobody yet.")
	}
	for _, a := range r.Access {
		line := dayTime(a.At) + " · " + a.Who
		if a.Detail != "" {
			line += " (" + a.Detail + ")"
		}
		d.Text(line + ": " + a.What)
		if a.Reason != nil {
			d.Note("Reason given: " + *a.Reason)
		}
	}
	return d.Bytes()
}

// ---------- FHIR R4 ----------

type obj = map[string]any

const (
	loinc   = "http://loinc.org"
	icd10   = "http://hl7.org/fhir/sid/icd-10"
	navidID = "https://navid.ng/fhir/navid-id"
)

var vitalLOINC = map[string][2]string{
	"pulse":   {"8867-4", "Heart rate"},
	"weight":  {"29463-7", "Body weight"},
	"glucose": {"15074-8", "Glucose [Moles/volume] in Blood"},
	"temp":    {"8310-5", "Body temperature"},
}

var ucum = map[string]string{"mmHg": "mm[Hg]", "bpm": "/min", "kg": "kg", "mmol/L": "mmol/L", "mg/dL": "mg/dL", "°C": "Cel"}

func ref(id string) obj { return obj{"reference": "urn:uuid:" + id} }

func cc(system, code, display string) obj {
	c := obj{"text": display}
	if code != "" {
		c["coding"] = []obj{{"system": system, "code": code, "display": display}}
	}
	return c
}

func fhirTime(t time.Time) string { return t.UTC().Format(time.RFC3339) }

func qty(v float64, unit string) obj {
	return obj{"value": v, "unit": unit, "system": "http://unitsofmeasure.org", "code": ucum[unit]}
}

// renderFHIR writes the record as a FHIR R4 collection Bundle another health
// system can import.
func renderFHIR(r *Record) ([]byte, error) {
	var entries []obj
	add := func(id string, res obj) {
		res["id"] = id
		entries = append(entries, obj{"fullUrl": "urn:uuid:" + id, "resource": res})
	}
	pat := ref(r.ID)

	p := obj{
		"resourceType": "Patient",
		"identifier":   []obj{{"system": navidID, "value": r.NavidID}},
		"name":         []obj{{"text": r.Name}},
	}
	if r.Sex != nil {
		g := "other"
		if *r.Sex == "female" || *r.Sex == "male" {
			g = *r.Sex
		}
		p["gender"] = g
	}
	if r.BirthDate != nil {
		p["birthDate"] = r.BirthDate.Format("2006-01-02")
	}
	if r.Phone != nil {
		p["telecom"] = []obj{{"system": "phone", "value": *r.Phone, "use": "mobile"}}
	}
	add(r.ID, p)

	for _, a := range r.Allergies {
		res := obj{
			"resourceType":   "AllergyIntolerance",
			"patient":        pat,
			"code":           obj{"text": a.Substance},
			"recordedDate":   fhirTime(a.At),
			"clinicalStatus": cc("http://terminology.hl7.org/CodeSystem/allergyintolerance-clinical", "active", "Active"),
		}
		if a.Reaction != nil {
			res["reaction"] = []obj{{"manifestation": []obj{{"text": *a.Reaction}}}}
		}
		add(a.ID, res)
	}
	for _, c := range r.Conditions {
		code := obj{"text": c.Name}
		if c.ICD10 != nil {
			code = cc(icd10, *c.ICD10, c.Name)
		}
		res := obj{"resourceType": "Condition", "subject": pat, "code": code, "recordedDate": fhirTime(c.At),
			"clinicalStatus": cc("http://terminology.hl7.org/CodeSystem/condition-clinical", "active", "Active")}
		if c.Since != nil {
			res["onsetDateTime"] = c.Since.Format("2006-01-02")
		}
		add(c.ID, res)
	}
	vitalsCat := []obj{cc("http://terminology.hl7.org/CodeSystem/observation-category", "vital-signs", "Vital Signs")}
	for _, v := range r.Vitals {
		res := obj{"resourceType": "Observation", "status": "final", "category": vitalsCat, "subject": pat,
			"effectiveDateTime": fhirTime(v.At)}
		if v.Kind == "bp" {
			res["code"] = cc(loinc, "85354-9", "Blood pressure panel")
			comp := []obj{{"code": cc(loinc, "8480-6", "Systolic blood pressure"), "valueQuantity": qty(v.Value, v.Unit)}}
			if v.Value2 != nil {
				comp = append(comp, obj{"code": cc(loinc, "8462-4", "Diastolic blood pressure"), "valueQuantity": qty(*v.Value2, v.Unit)})
			}
			res["component"] = comp
		} else {
			l := vitalLOINC[v.Kind]
			if v.Kind == "glucose" && v.Unit == "mg/dL" {
				l = [2]string{"2339-0", "Glucose [Mass/volume] in Blood"}
			}
			res["code"] = cc(loinc, l[0], l[1])
			res["valueQuantity"] = qty(v.Value, v.Unit)
		}
		add(v.ID, res)
	}

	encStatus := map[string]string{"booked": "planned", "waiting": "arrived", "in_progress": "in-progress",
		"note_to_sign": "finished", "completed": "finished", "cancelled": "cancelled", "no_show": "cancelled"}
	for _, v := range r.Visits {
		st := encStatus[v.Status]
		if st == "" {
			st = "unknown"
		}
		add(v.ID, obj{
			"resourceType": "Encounter",
			"status":       st,
			"class":        obj{"system": "http://terminology.hl7.org/CodeSystem/v3-ActCode", "code": "VR", "display": "virtual"},
			"subject":      pat,
			"period":       obj{"start": fhirTime(v.Start), "end": fhirTime(v.End)},
			"participant":  []obj{{"individual": obj{"display": v.Doctor + ", " + v.Specialty}}},
			"reasonCode":   []obj{{"text": v.Reason}},
		})
		if n := v.Note; n != nil {
			var sections []obj
			for _, s := range [][2]string{{"Subjective", n.Subjective}, {"Objective", n.Objective},
				{"Assessment", n.Assessment}, {"Plan", n.Plan}, {"Advice", strings.Join(n.Advice, "\n")},
				{"Follow-up", str(n.FollowUp)}, {"Warning signs", str(n.WarningSigns)}} {
				if strings.TrimSpace(s[1]) != "" {
					sections = append(sections, obj{"title": s[0], "text": narrative(s[1])})
				}
			}
			comp := obj{
				"resourceType": "Composition",
				"status":       "final",
				"type":         cc(loinc, "11506-3", "Progress note"),
				"subject":      pat,
				"encounter":    ref(v.ID),
				"date":         fhirTime(n.SignedAt),
				"author":       []obj{{"display": v.Doctor}},
				"title":        "Visit note",
				"section":      sections,
			}
			for _, code := range n.ICD10 {
				sections = append(sections, obj{"title": "Diagnosis", "code": cc(icd10, code, code)})
			}
			comp["section"] = sections
			add(derive(v.ID, "note"), comp)
		}
	}

	rxStatus := map[string]string{"valid": "active", "used": "completed", "expired": "stopped", "cancelled": "cancelled"}
	for _, rx := range r.Prescriptions {
		for _, it := range rx.Items {
			text := fmt.Sprintf("%s, %s for %d days", it.Dose, it.Frequency, it.Days)
			if it.Instructions != nil {
				text += ". " + *it.Instructions
			}
			res := obj{
				"resourceType":              "MedicationRequest",
				"identifier":                []obj{{"system": "https://navid.ng/fhir/rx-code", "value": rx.Code}},
				"status":                    rxStatus[rx.Status],
				"intent":                    "order",
				"medicationCodeableConcept": obj{"text": it.Drug},
				"subject":                   pat,
				"authoredOn":                fhirTime(rx.SignedAt),
				"requester":                 obj{"display": rx.Doctor},
				"dosageInstruction":         []obj{{"text": text}},
				"dispenseRequest":           obj{"validityPeriod": obj{"start": fhirTime(rx.SignedAt), "end": fhirTime(rx.ValidUntil)}},
				"note":                      []obj{{"text": "Quantity: " + it.Quantity}},
			}
			if rx.VisitID != nil {
				res["encounter"] = ref(*rx.VisitID)
			}
			add(it.ID, res)
		}
	}

	for _, o := range r.Labs {
		var codes []obj
		for _, t := range o.Tests {
			codes = append(codes, obj{"text": t})
		}
		sr := obj{
			"resourceType": "ServiceRequest",
			"identifier":   []obj{{"system": "https://navid.ng/fhir/lab-code", "value": o.Code}},
			"status":       "active",
			"intent":       "order",
			"code":         obj{"text": strings.Join(o.Tests, ", ")},
			"subject":      pat,
			"authoredOn":   fhirTime(o.At),
			"requester":    obj{"display": o.Doctor},
			"performer":    []obj{{"display": o.Lab}},
		}
		if o.VisitID != nil {
			sr["encounter"] = ref(*o.VisitID)
		}
		if res := o.Result; res != nil {
			sr["status"] = "completed"
			conclusion := str(res.Summary)
			if res.Comment != nil {
				conclusion = strings.TrimSpace(conclusion + "\nDoctor's comment: " + *res.Comment)
			}
			dr := obj{
				"resourceType": "DiagnosticReport",
				"status":       "final",
				"category":     []obj{cc("http://terminology.hl7.org/CodeSystem/v2-0074", "LAB", "Laboratory")},
				"code":         obj{"text": strings.Join(o.Tests, ", ")},
				"subject":      pat,
				"basedOn":      []obj{ref(o.ID)},
				"issued":       fhirTime(res.ReleasedAt),
				"performer":    []obj{{"display": o.Lab}},
				"conclusion":   conclusion,
			}
			if res.Abnormal {
				dr["conclusionCode"] = []obj{cc("http://terminology.hl7.org/CodeSystem/v3-ObservationInterpretation", "A", "Abnormal")}
			}
			add(res.ID, dr)
		}
		add(o.ID, sr)
	}

	for _, m := range r.Messages {
		res := obj{"resourceType": "Communication", "status": "completed", "subject": pat,
			"sent": fhirTime(m.At), "payload": []obj{{"contentString": m.Body}}}
		if m.FromPatient {
			res["sender"] = obj{"display": m.From}
		} else {
			res["sender"] = obj{"display": m.From}
			res["recipient"] = []obj{pat}
		}
		add(m.ID, res)
	}

	bundle := obj{
		"resourceType": "Bundle",
		"type":         "collection",
		"timestamp":    fhirTime(r.MadeAt),
		"identifier":   obj{"system": navidID, "value": r.NavidID},
		"entry":        entries,
	}
	return json.MarshalIndent(bundle, "", " ")
}

// derive makes a stable UUID for a resource that has no row of its own.
func derive(id, kind string) string {
	h := sha1.Sum([]byte(kind + ":" + id))
	h[6] = h[6]&0x0f | 0x50
	h[8] = h[8]&0x3f | 0x80
	x := hex.EncodeToString(h[:16])
	return x[:8] + "-" + x[8:12] + "-" + x[12:16] + "-" + x[16:20] + "-" + x[20:]
}

func narrative(text string) obj {
	var b strings.Builder
	b.WriteString(`<div xmlns="http://www.w3.org/1999/xhtml">`)
	for i, line := range strings.Split(text, "\n") {
		if i > 0 {
			b.WriteString("<br/>")
		}
		b.WriteString(htmlEscape(line))
	}
	b.WriteString("</div>")
	return obj{"status": "generated", "div": b.String()}
}

func htmlEscape(s string) string {
	return strings.NewReplacer("&", "&amp;", "<", "&lt;", ">", "&gt;", `"`, "&quot;", "'", "&#39;").Replace(s)
}
