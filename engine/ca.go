package main

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/pem"
	"errors"
	"math/big"
	"os"
	"sort"
	"sync"
	"time"
)

// Certificates, made on this Mac and never shared:
//
//	root    trusted by macOS for this user. Its key is thrown away right after signing the issuer.
//	issuer  critical name constraint: valid only for interceptHosts. Key kept, mode 0600.
//	leaf    90 days, in memory only.
//
// So even someone who reads the stored key cannot impersonate any other site.
const loginHost = "katalk.kakao.com"

func interceptHosts() []string {
	hosts := []string{loginHost}
	for h := range adHosts {
		hosts = append(hosts, h)
	}
	sort.Strings(hosts[1:])
	return hosts
}

func caCertPath() string { return statePath("ca/ca.pem") } // the root
func issuerPath() string { return statePath("ca/issuer.pem") }

type authority struct {
	root, issuer *x509.Certificate
	key          *ecdsa.PrivateKey

	mu   sync.Mutex
	leaf *tls.Certificate
}

func serial() *big.Int {
	n, _ := rand.Int(rand.Reader, new(big.Int).Lsh(big.NewInt(1), 120))
	return n
}

func readCert(path string) (*x509.Certificate, []byte, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, nil, err
	}
	block, rest := pem.Decode(data)
	if block == nil {
		return nil, nil, errors.New("damaged certificate file")
	}
	cert, err := x509.ParseCertificate(block.Bytes)
	return cert, rest, err
}

func loadCA() (*authority, error) {
	root, _, err := readCert(caCertPath())
	if err != nil {
		return nil, err
	}
	issuer, rest, err := readCert(issuerPath())
	if err != nil {
		return nil, err
	}
	block, _ := pem.Decode(rest)
	if block == nil {
		return nil, errors.New("issuer key missing")
	}
	key, err := x509.ParseECPrivateKey(block.Bytes)
	if err != nil {
		return nil, err
	}
	if !key.PublicKey.Equal(issuer.PublicKey) || issuer.CheckSignatureFrom(root) != nil {
		return nil, errors.New("certificates do not match")
	}
	if time.Until(issuer.NotAfter) < 100*24*time.Hour {
		return nil, errors.New("certificate expires soon")
	}
	return &authority{root: root, issuer: issuer, key: key}, nil
}

func createCA() (*authority, error) {
	rootKey, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return nil, err
	}
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return nil, err
	}
	now := time.Now()
	tmpl := func(name string) *x509.Certificate {
		return &x509.Certificate{
			SerialNumber:                serial(),
			Subject:                     pkix.Name{CommonName: name, Organization: []string{"Kalm"}},
			NotBefore:                   now.Add(-24 * time.Hour),
			NotAfter:                    now.AddDate(10, 0, 0),
			KeyUsage:                    x509.KeyUsageCertSign | x509.KeyUsageCRLSign,
			BasicConstraintsValid:       true,
			IsCA:                        true,
			PermittedDNSDomainsCritical: true,
			PermittedDNSDomains:         interceptHosts(),
		}
	}
	rootTmpl, issuerTmpl := tmpl("Kalm Local Root (KakaoTalk only)"), tmpl("Kalm Local Issuer (KakaoTalk only)")
	rootTmpl.MaxPathLen = 1
	issuerTmpl.MaxPathLenZero = true
	rootDER, err := x509.CreateCertificate(rand.Reader, rootTmpl, rootTmpl, &rootKey.PublicKey, rootKey)
	if err != nil {
		return nil, err
	}
	root, err := x509.ParseCertificate(rootDER)
	if err != nil {
		return nil, err
	}
	issuerDER, err := x509.CreateCertificate(rand.Reader, issuerTmpl, root, &key.PublicKey, rootKey)
	if err != nil {
		return nil, err
	}
	keyDER, err := x509.MarshalECPrivateKey(key)
	if err != nil {
		return nil, err
	}
	bundle := append(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: issuerDER}),
		pem.EncodeToMemory(&pem.Block{Type: "EC PRIVATE KEY", Bytes: keyDER})...)
	if err := writeAtomic(issuerPath(), bundle, 0o600); err != nil {
		return nil, err
	}
	if err := writeAtomic(caCertPath(), pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: rootDER}), 0o644); err != nil {
		return nil, err
	}
	return loadCA()
}

func (a *authority) issue(hosts []string) (*tls.Certificate, error) {
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return nil, err
	}
	now := time.Now()
	der, err := x509.CreateCertificate(rand.Reader, &x509.Certificate{
		SerialNumber: serial(),
		Subject:      pkix.Name{CommonName: hosts[0]},
		NotBefore:    now.Add(-24 * time.Hour),
		NotAfter:     now.AddDate(0, 0, 90),
		KeyUsage:     x509.KeyUsageDigitalSignature,
		ExtKeyUsage:  []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
		DNSNames:     hosts,
	}, a.issuer, &key.PublicKey, a.key)
	if err != nil {
		return nil, err
	}
	leaf, err := x509.ParseCertificate(der)
	if err != nil {
		return nil, err
	}
	return &tls.Certificate{Certificate: [][]byte{der, a.issuer.Raw, a.root.Raw}, PrivateKey: key, Leaf: leaf}, nil
}

// certificate returns the server certificate, renewed before it runs out.
func (a *authority) certificate() (*tls.Certificate, error) {
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.leaf == nil || time.Until(a.leaf.Leaf.NotAfter) < 7*24*time.Hour {
		leaf, err := a.issue(interceptHosts())
		if err != nil {
			return nil, err
		}
		a.leaf = leaf
	}
	return a.leaf, nil
}

// trusted asks macOS whether apps will accept our certificate.
func (a *authority) trusted() bool {
	leaf, err := a.certificate()
	return err == nil && systemTrusts(leaf.Certificate, loginHost) && systemTrusts(leaf.Certificate, "serv.ds.kakao.com")
}
