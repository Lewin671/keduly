package io.github.lewin671.keduly

import io.github.lewin671.keduly.core.SignInLink
import io.github.lewin671.keduly.core.parseSignInLink
import org.junit.Assert.assertEquals
import org.junit.Test

class SignInLinkTest {
    @Test fun takesTheOriginAndCode() {
        assertEquals(SignInLink.Code("https://keduly.example.com", "Ab3_x-9"), parseSignInLink("https://keduly.example.com/#signin=Ab3_x-9"))
        assertEquals(SignInLink.Code("http://192.0.2.1:8080", "abc"), parseSignInLink(" http://192.0.2.1:8080#signin=abc\n"))
        assertEquals(SignInLink.Code("https://keduly.example.com", "abc"), parseSignInLink("https://Keduly.Example.com/#signin=abc"))
        assertEquals(SignInLink.Code("https://keduly.example.com", "abc"), parseSignInLink("https://keduly.example.com:443/#signin=abc"))
    }

    @Test fun tellsAnApprovalLinkApart() {
        assertEquals(SignInLink.Approval, parseSignInLink("https://keduly.example.com/#approve=cuzdsntqa4txq2ct"))
    }

    @Test fun refusesAnythingElse() {
        for (text in listOf(
            "", "abc", "https://keduly.example.com/", "https://keduly.example.com/path#signin=abc",
            "https://keduly.example.com/#signin=", "https://keduly.example.com/#signin=a b",
            "https://user@keduly.example.com/#signin=abc", "ftp://keduly.example.com/#signin=abc",
            "see https://keduly.example.com/#signin=abc",
        )) assertEquals(text, SignInLink.NotALink, parseSignInLink(text))
    }
}
