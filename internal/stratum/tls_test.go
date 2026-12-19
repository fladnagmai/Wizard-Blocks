package stratum

import (
	"bufio"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/json"
	"encoding/pem"
	"math/big"
	"net"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func writeSelfSignedCert(t *testing.T) (certPath, keyPath string) {
	t.Helper()
	priv, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	tmpl := x509.Certificate{
		SerialNumber: big.NewInt(1),
		Subject:      pkix.Name{CommonName: "127.0.0.1"},
		NotBefore:    time.Now().Add(-time.Hour),
		NotAfter:     time.Now().Add(24 * time.Hour),
		KeyUsage:     x509.KeyUsageKeyEncipherment | x509.KeyUsageDigitalSignature,
		ExtKeyUsage:  []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
		IPAddresses:  []net.IP{net.ParseIP("127.0.0.1")},
	}
	der, err := x509.CreateCertificate(rand.Reader, &tmpl, &tmpl, &priv.PublicKey, priv)
	if err != nil {
		t.Fatal(err)
	}
	keyDER, err := x509.MarshalECPrivateKey(priv)
	if err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	certPath = filepath.Join(dir, "cert.pem")
	keyPath = filepath.Join(dir, "key.pem")
	if err := os.WriteFile(certPath, pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(keyPath, pem.EncodeToMemory(&pem.Block{Type: "EC PRIVATE KEY", Bytes: keyDER}), 0o600); err != nil {
		t.Fatal(err)
	}
	return certPath, keyPath
}

func checkStratumHandshake(t *testing.T, conn net.Conn) {
	t.Helper()
	_ = conn.SetDeadline(time.Now().Add(5 * time.Second))
	r := bufio.NewReader(conn)
	send := func(id int, method string, params any) {
		b, _ := json.Marshal(map[string]any{"id": id, "method": method, "params": params})
		if _, err := conn.Write(append(b, '\n')); err != nil {
			t.Fatalf("write %s: %v", method, err)
		}
	}
	send(1, "mining.subscribe", []string{"testminer/1.0"})
	send(2, "mining.authorize", []string{"rig1", "x"})

	gotSub, gotAuth := false, false
	for !gotSub || !gotAuth {
		line, err := r.ReadBytes('\n')
		if err != nil {
			t.Fatalf("read: %v", err)
		}
		var msg struct {
			ID     *int            `json:"id"`
			Result json.RawMessage `json:"result"`
			Error  json.RawMessage `json:"error"`
		}
		if err := json.Unmarshal(line, &msg); err != nil {
			t.Fatalf("unmarshal %q: %v", line, err)
		}
		if msg.ID == nil {
			continue
		}
		if string(msg.Error) != "null" {
			t.Fatalf("unexpected stratum error for id %d: %s", *msg.ID, msg.Error)
		}
		if *msg.ID == 1 {
			gotSub = true
		}
		if *msg.ID == 2 && string(msg.Result) == "true" {
			gotAuth = true
		}
	}
}

func TestStratumTLSListener(t *testing.T) {
	certPath, keyPath := writeSelfSignedCert(t)
	cfg := testConfig()
	cfg.ListenTLS = "127.0.0.1:0"
	cfg.TLSCert = certPath
	cfg.TLSKey = keyPath
	cfg.MaxConnsPerIP = 10

	srv := testServer(t, cfg)
	if err := srv.Listen(); err != nil {
		t.Fatalf("Listen: %v", err)
	}
	if srv.AddrTLS() == "" {
		t.Fatal("expected non-empty TLS listen address")
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	done := make(chan struct{})
	go func() {
		_ = srv.Serve(ctx)
		close(done)
	}()
	defer func() { srv.Close(); cancel(); <-done }()

	// Plain TCP continues to work normally.
	tcpConn, err := net.DialTimeout("tcp", srv.Addr(), 5*time.Second)
	if err != nil {
		t.Fatalf("tcp dial: %v", err)
	}
	defer tcpConn.Close()
	checkStratumHandshake(t, tcpConn)

	// TLS listener reuses the exact same session handler.
	tlsConn, err := tls.Dial("tcp", srv.AddrTLS(), &tls.Config{InsecureSkipVerify: true})
	if err != nil {
		t.Fatalf("tls dial: %v", err)
	}
	defer tlsConn.Close()
	checkStratumHandshake(t, tlsConn)
}

func TestStratumTLSBadCertFailsCleanly(t *testing.T) {
	cfg := testConfig()
	cfg.ListenTLS = "127.0.0.1:0"
	cfg.TLSCert = "/nonexistent/cert.pem"
	cfg.TLSKey = "/nonexistent/key.pem"
	srv := testServer(t, cfg)
	if err := srv.Listen(); err == nil {
		srv.Close()
		t.Fatal("expected error for missing TLS cert/key")
	}
}
