package main

import (
	"fmt"
	"log"
	"net/http"
	"os"
)

func main() {
	version := os.Getenv("VERSION")
	if version == "" {
		version = "v1"
	}
	enableFeatureX := os.Getenv("ENABLE_FEATURE_X") == "true"

	http.HandleFunc("/ping", func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprintf(w, "pong from %s", version)
	})

	http.HandleFunc("/feature", func(w http.ResponseWriter, r *http.Request) {
		// v2: фича включается заголовком X-Feature-Enabled: true
		if version == "v2" && r.Header.Get("X-Feature-Enabled") == "true" {
			fmt.Fprintf(w, "Feature enabled on %s", version)
			return
		}
		// v1 / v2 без заголовка: фича только если ENABLE_FEATURE_X=true
		if enableFeatureX {
			fmt.Fprintf(w, "Feature X is enabled! (%s)", version)
			return
		}
		http.NotFound(w, r)
	})

	log.Printf("Server running on :8080, version=%s, featureX=%v", version, enableFeatureX)
	log.Fatal(http.ListenAndServe(":8080", nil))
}