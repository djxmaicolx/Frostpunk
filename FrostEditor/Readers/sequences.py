"""zip con validación de longitudes para el Python 3.9 de las herramientas de Apple."""
def strict_zip(*items):
    if len({len(group) for group in items})>1:
        raise ValueError('Longitudes incompatibles')
    return zip(*items)
