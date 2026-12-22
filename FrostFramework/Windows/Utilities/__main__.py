"""Punto de entrada de Tool.pyz con el intérprete embebido en b12."""
import sys

try:
    from utility import main
    main()
except Exception as error:
    if sys.stderr:
        print('ERROR ·', str(error)[:450], file=sys.stderr)
    sys.exit(1)
