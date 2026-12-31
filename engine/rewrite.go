package main

import (
	"bytes"
	"encoding/json"
)

// rewriteLogin changes the single "countryIso":"KR" of a successful login response
// to "US" in place, leaving every other byte as it was. ok is false when the
// response is not a successful login.
func rewriteLogin(body []byte) (out []byte, result string, ok bool) {
	var head struct {
		Status *json.Number `json:"status"`
	}
	if json.Unmarshal(body, &head) != nil || head.Status == nil || head.Status.String() != "0" {
		return body, "", false
	}
	dec := json.NewDecoder(bytes.NewReader(body))
	dec.UseNumber()
	type level struct {
		object, key bool // key: next string is a key
	}
	var stack []level
	var last string
	var hits []int // end offsets of "KR" values
	seen := 0
	valueDone := func() {
		if n := len(stack); n > 0 && stack[n-1].object {
			stack[n-1].key = true
		}
	}
	for {
		tok, err := dec.Token()
		if err != nil {
			break
		}
		switch t := tok.(type) {
		case json.Delim:
			switch t {
			case '{':
				stack = append(stack, level{true, true})
			case '[':
				stack = append(stack, level{})
			default:
				stack = stack[:len(stack)-1]
				valueDone()
			}
			last = ""
			continue
		case string:
			if n := len(stack); n > 0 && stack[n-1].object && stack[n-1].key {
				last = t
				stack[n-1].key = false
				continue
			}
			if last == "countryIso" {
				seen++
				if t == "KR" {
					hits = append(hits, int(dec.InputOffset()))
				}
			}
		}
		last = ""
		valueDone()
	}
	if len(hits) == 0 && seen > 0 {
		return body, loginNotNeeded, true
	}
	if len(hits) != 1 {
		return body, loginUnknown, true
	}
	end := hits[0]
	if end < 4 || string(body[end-4:end]) != `"KR"` {
		return body, loginUnknown, true
	}
	out = bytes.Clone(body)
	copy(out[end-3:end-1], "US")
	return out, loginRewritten, true
}
