import sys

if "--json" in sys.argv[1:]:
    # The noctalia panel's way in (jsonmode.py): no screen, JSON lines out.
    from .jsonmode import main as json_main

    sys.exit(json_main([a for a in sys.argv[1:] if a != "--json"]))

from .app import main

main()
