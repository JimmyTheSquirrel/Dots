package home.asgard.shell;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;

/**
 * One question to one DNS server, "what is the IPv4 address of this name",
 * asked by the app itself.
 *
 * For when the phone's own lookup can't find a tailnet name though Tailscale is
 * on: Android's Private DNS set to a provider sends every app's lookups there,
 * and a public server has never heard of Asgard. Tailscale's own DNS server
 * still answers whoever asks it (Reach.java). Nothing Android in here, so it
 * runs on a desktop JVM for testing.
 */
final class Dns {
    static final int PORT = 53;

    private Dns() { }

    /** The address, or null when the server answered but doesn't know the name.
     *  A SocketTimeoutException means nothing came back at all. */
    static InetAddress ask(InetAddress server, int port, String name, int timeoutMs) throws IOException {
        int id = new SecureRandom().nextInt(0x10000);
        byte[] q = question(id, name);
        try (DatagramSocket s = new DatagramSocket()) {
            s.setSoTimeout(timeoutMs);
            s.connect(new InetSocketAddress(server, port)); // only this server's answers come in
            s.send(new DatagramPacket(q, q.length));
            byte[] buf = new byte[1500];
            DatagramPacket p = new DatagramPacket(buf, buf.length);
            s.receive(p);
            return address(buf, p.getLength(), id);
        }
    }

    static byte[] question(int id, String name) throws IOException {
        ByteArrayOutputStream o = new ByteArrayOutputStream();
        o.write(id >> 8); o.write(id);
        o.write(1); o.write(0);             // a plain question, please look it up
        o.write(0); o.write(1);             // one of them
        for (int i = 0; i < 6; i++) o.write(0);
        for (String label : name.split("\\.")) {
            byte[] b = label.getBytes(StandardCharsets.US_ASCII);
            if (b.length == 0 || b.length > 63) throw new IOException("not a name: " + name);
            o.write(b.length);
            o.write(b, 0, b.length);
        }
        o.write(0);
        o.write(0); o.write(1);             // A
        o.write(0); o.write(1);             // IN
        return o.toByteArray();
    }

    /** The first A record in an answer; null when there is none. */
    static InetAddress address(byte[] p, int len, int id) throws IOException {
        if (len < 12 || u16(p, 0, len) != id || (p[2] & 0x80) == 0) throw new IOException("not an answer");
        if ((p[3] & 15) != 0) return null;  // no such name, or it won't say
        int at = 12;
        for (int n = u16(p, 4, len); n > 0; n--) at = pastName(p, at, len) + 4;
        for (int n = u16(p, 6, len); n > 0; n--) {
            at = pastName(p, at, len);
            int type = u16(p, at, len), size = u16(p, at + 8, len);
            at += 10;
            if (at + size > len) throw new IOException("a torn answer");
            if (type == 1 && size == 4) {
                return InetAddress.getByAddress(new byte[] { p[at], p[at + 1], p[at + 2], p[at + 3] });
            }
            at += size;                     // a CNAME on the way to it, say
        }
        return null;
    }

    private static int pastName(byte[] p, int at, int len) throws IOException {
        while (true) {
            if (at >= len) throw new IOException("a torn answer");
            int n = p[at] & 0xff;
            if (n == 0) return at + 1;
            if (n >= 0xc0) return at + 2;   // the rest is written further up
            at += n + 1;
        }
    }

    private static int u16(byte[] p, int at, int len) throws IOException {
        if (at < 0 || at + 2 > len) throw new IOException("a torn answer");
        return (p[at] & 0xff) << 8 | p[at + 1] & 0xff;
    }
}
