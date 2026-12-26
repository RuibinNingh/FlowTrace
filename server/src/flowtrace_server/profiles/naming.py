from unicodedata import category, normalize

import regex

from flowtrace_server.auth.errors import ApiError


def clean_name(value: str) -> str:
    if any(category(char) in {"Cc", "Cf", "Cs", "Zl", "Zp"} and char != "\u200d" for char in value):
        raise ApiError("name_invalid", 422)
    cleaned = normalize("NFC", value.strip())
    characters = regex.findall(r"\X", cleaned)
    if (
        not 1 <= len(characters) <= 20
        or len(cleaned.encode("utf-16-le")) > 80
        or any(not any(category(char)[0] in "LNPSZ" for char in item) for item in characters)
    ):
        raise ApiError("name_invalid", 422)
    return cleaned
