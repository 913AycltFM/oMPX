######################################################################
# oMPX Liquidsoap Preview Script
# Local-only HTTP preview output for the Web UI.
######################################################################

# Keep the preview listener bound to localhost.
settings.harbor.bind_addrs := ["127.0.0.1"]

set("log.file", "/home/ompx/logs/liquidsoap-preview.log")
set("server.telnet", true)
set("server.telnet.port", 1235)
set("server.telnet.bind_addr", "127.0.0.1")

# Test source. Replace with the configured program source when the
# full processing pipeline is enabled.
input = sine()
post_gain = amplify(2.0, input)

# Liquidsoap 2.2 output.harbor takes the encoder and source as
# positional arguments. Both user and password are required when
# password protection is enabled. The service is localhost-only.
output.harbor(
  %wav,
  mount="/preview.wav",
  port=8088,
  user="ompx",
  password="ompx-local-preview",
  post_gain
)
