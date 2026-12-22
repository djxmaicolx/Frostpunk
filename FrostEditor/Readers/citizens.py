import laws

def texts(row, langs):
    return laws.title(row, langs) if row.get("display") else {}
