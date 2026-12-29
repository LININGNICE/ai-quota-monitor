// Node 24 zlib.zstdCompressSync 生成。默认级别 3，far 使用 19，smallWindow 关闭内容大小并设 windowLog = 10。
enum Frames {
    static let emptyPlain = "KLUv/SAAAQAA"

    static let emptyChecked = "KLUv/SQAAQAAmenYUQ=="

    static let tinyPlain = "KLUv/SABCQAA/w=="

    static let tinyChecked = "KLUv/SQBCQAA/0R1C6Y="

    static let repeatedPlain = "KLUv/aDgkwQAXAAAGHh5egEA+v/mbghMAAAIegEA/P85EAJNAAAIeQEA3BMdCAE="

    static let repeatedChecked = "KLUv/aTgkwQAXAAAGHh5egEA+v/mbghMAAAIegEA/P85EAJNAAAIeQEA3BMdCAFIFWLF"

    static let randomPlain = """
        KLUv/WABAAkIAD7SdUy2Vas2J46CYTgQ43BPkXW4RRzLdwLGLKc4oFWov6+/TyslQA6tNRtHWSbYC1uJaMbCvIOa0xQ7dClY
        Ixj8d6OzX4lAoU+c+Yvc1Af+1NeNHaifHR97Fhalmig4Krwi/hDdjpIVh+11ItHqJNWJ91opLnS3G7+67kCFwcCbWC9gJwcI
        Ee/lWBykn3tXAd7p+Xtgr2cGd/Ar7zsYXQ69ngzZD4uMGwoPrkz+3TvVzC9IyBmJNb+QrWgAXmUkCW32+i7/csTprkch+vut
        34rc0tnoDvwdhwvpc2PmJ573fj/XUbLacAycPZ0x+MjHPTBe8tjDyg8C+6BQsB0dySaZ
        """

    static let randomChecked = """
        KLUv/WQBAAkIAD7SdUy2Vas2J46CYTgQ43BPkXW4RRzLdwLGLKc4oFWov6+/TyslQA6tNRtHWSbYC1uJaMbCvIOa0xQ7dClY
        Ixj8d6OzX4lAoU+c+Yvc1Af+1NeNHaifHR97Fhalmig4Krwi/hDdjpIVh+11ItHqJNWJ91opLnS3G7+67kCFwcCbWC9gJwcI
        Ee/lWBykn3tXAd7p+Xtgr2cGd/Ar7zsYXQ69ngzZD4uMGwoPrkz+3TvVzC9IyBmJNb+QrWgAXmUkCW32+i7/csTprkch+vut
        34rc0tnoDvwdhwvpc2PmJ573fj/XUbLacAycPZ0x+MjHPTBe8tjDyg8C+6BQsB0dySaZ9vltSA==
        """

    static let records1Plain = """
        KLUv/WBhG40aAGbXNBiQudABUwqQ/qEp/p+5SZmkTCltyNytwAU2ACoAKgDkdyjzaIv2mcwtksYPTgn5HYpLbomtiuifEbFb
        MrEVFgYDwhCgIEggGCgKDgQMh4EwAAwYEgI1O+KgFfGXMvWcybirxI/QK2s05jUk91TokpMNqSL6Z0Ts0vOGi7R3SgLkNsqi
        15DcU6HXQdZofJyJq8RvxqRMPUfccWNUp7mMpWa54qgV1WkuYwmFhaGK6J8R3y25b7xInykhv0OZx7RoH5lbpH3IlJDfobjk
        NlxF9M+I2G2CIKhSu1+fNbIMCBHw2lQdEkggCGSapieRQWhmZrZtElZXXSCS4ywZJKWKmIo5SxifICphpMSg7yAiwzyU9rJb
        QhL1YLDZeUCp942VwQ5AJ3x77qVJc+DAaRWtM/dZV2RDlW/8J2deBoYH2oyvRDtU+R2OjibLFVLxeDjYiVVtRVq3GhNmbFkE
        cZSyEw6fe1KtOWFbqHXdrF8oq2vSqNGVFvpg0FzSW9IyQwKVaKHxu4xkcw3BMhn8o6qeIa2N9aSyjz9XcWpquZ1O+XRT2fr0
        RD8izhw4cFtlF+bu6hLZUnlImc7nCgZQpXKoNM9OrAPlfY0cN3FNSPIVcgRUfbeJpFR6XNR4Ki1kofXrDuAo028q2Cq3urye
        WNQIRMTw3FFAU2Q6oR2iHBiOTqWFHL6X6lnME0UCi4nwziintnM1VoKNkulHNCVISI8WscuNv/e5d/uj2uQV4xt7PViqLHYm
        eQEk99rByoUIjt/GmJKAqRNKmK/H2RotpOAbNBTbTsw5JGztUW4pNBn/tnw955VhCz9lfGMvD+rXis6lGwBNsYwzf2qEIBdk
        g+ATS9LlFSIgFTjKwiWmHd7n9R8JM1dEFt6VDjoZwoXriqjTLnKd25j5bWx7q+UwRF36lMgdIfltDytAhCQ7+G2eFh5fJFta
        7NouMDCYkLVTeTsuK2K0DfQN7UjmsSPZqXCi/Wm/5+Y0aEJzl+GHvohaH8r+TRJdzFxCb6Mr3NKqDrJ1kKF8b05OQiEJztQF
        jpjWdpyZfyTMXJHsVrDJKxbbGBgogEaB9tjwGZsLPHkh78KrS/iEcBWp1jsc6IznVaVxiMisI44KOQfp4JpqC4i2Ag==
        """

    static let records1Checked = """
        KLUv/WRhG40aAGbXNBiQudABUwqQ/qEp/p+5SZmkTCltyNytwAU2ACoAKgDkdyjzaIv2mcwtksYPTgn5HYpLbomtiuifEbFb
        MrEVFgYDwhCgIEggGCgKDgQMh4EwAAwYEgI1O+KgFfGXMvWcybirxI/QK2s05jUk91TokpMNqSL6Z0Ts0vOGi7R3SgLkNsqi
        15DcU6HXQdZofJyJq8RvxqRMPUfccWNUp7mMpWa54qgV1WkuYwmFhaGK6J8R3y25b7xInykhv0OZx7RoH5lbpH3IlJDfobjk
        NlxF9M+I2G2CIKhSu1+fNbIMCBHw2lQdEkggCGSapieRQWhmZrZtElZXXSCS4ywZJKWKmIo5SxifICphpMSg7yAiwzyU9rJb
        QhL1YLDZeUCp942VwQ5AJ3x77qVJc+DAaRWtM/dZV2RDlW/8J2deBoYH2oyvRDtU+R2OjibLFVLxeDjYiVVtRVq3GhNmbFkE
        cZSyEw6fe1KtOWFbqHXdrF8oq2vSqNGVFvpg0FzSW9IyQwKVaKHxu4xkcw3BMhn8o6qeIa2N9aSyjz9XcWpquZ1O+XRT2fr0
        RD8izhw4cFtlF+bu6hLZUnlImc7nCgZQpXKoNM9OrAPlfY0cN3FNSPIVcgRUfbeJpFR6XNR4Ki1kofXrDuAo028q2Cq3urye
        WNQIRMTw3FFAU2Q6oR2iHBiOTqWFHL6X6lnME0UCi4nwziintnM1VoKNkulHNCVISI8WscuNv/e5d/uj2uQV4xt7PViqLHYm
        eQEk99rByoUIjt/GmJKAqRNKmK/H2RotpOAbNBTbTsw5JGztUW4pNBn/tnw955VhCz9lfGMvD+rXis6lGwBNsYwzf2qEIBdk
        g+ATS9LlFSIgFTjKwiWmHd7n9R8JM1dEFt6VDjoZwoXriqjTLnKd25j5bWx7q+UwRF36lMgdIfltDytAhCQ7+G2eFh5fJFta
        7NouMDCYkLVTeTsuK2K0DfQN7UjmsSPZqXCi/Wm/5+Y0aEJzl+GHvohaH8r+TRJdzFxCb6Mr3NKqDrJ1kKF8b05OQiEJztQF
        jpjWdpyZfyTMXJHsVrDJKxbbGBgogEaB9tjwGZsLPHkh78KrS/iEcBWp1jsc6IznVaVxiMisI44KOQfp4JpqC4i2Au+vqMU=
        """

    static let records3Plain = """
        KLUv/WBhG3UbAMaVMRiQKelTFDz9Q1OwuyyalFKmlNIG1T8qcAEyACcAJgCfR1u0kc8tksYZlDp5KrxLboitimhG5LdbErEZ
        ForiUAgkChAJBwkDhIECYByKAIJCITMvU4eyj3GVOHJ6ZY2GTAl9LD1dct94FdGMyG+XnjdcpE2lTp4KA2Pp6bJGg7K7SpzJ
        XqYO5e64MaohmYtfs1xx1IpqSObi1+yIg1bEhoWiimhG5HdLrkhSJ0+Fn1u0kc8tSp08Fd4ltyqimd9uyW2waEroAYInqKLL
        t88acgwIEegaVckDEkAgEAQaTZaTCCGamZltGxIsUnkhpRRFYMLbKFkvcxf9v34qIXHEw34MJEygb14BCBYINH4jESyNRNmk
        8qAMjwFagIWzBIgQur/gfeLk1hzQ8kFl4QasdwAo+XE1UDKps69EYakdw9aID5fugAi0PIgWkI4iHBo2Vag0lRoOsABteuOp
        oaiwARTTFGOS8sJYHDYIwd4rns2dauzci7N69rMCfUyF57EqkFE4yB+kxEcyVw6Vtx5TMxh1s08hBaYe4dEdMpaaRBF6WNB0
        B5DofmUi8CgS+abMhSPUCPrnPSJp3XR9arLdZJ/bDzxIBQjjqAH3p5KJxcmew9BzoUB6jKxa4586oOLY4K6Sl0LEXiMqQg8I
        Pt+FKdMAvpTE/rjBiO4e8WpOqj1aTxbbVT7X/UQpPREd4X37UPnDBA/QDTCghsofhHW1hHRhniQvaFqFv0JjKZr2JUlCEdF/
        JVhiifVi3165/eK9eGnv1ETJY+VAXbVmFRrL5HgOdbRyEH8P2d9tQ6xD5NXsIeYaxvEanSrYwgMKmPORITmMUFxgBI6C+q7J
        eNcLoDUxx8qBXmkV/RkdQOcTBP2tw08UcqoLSSKuGIp/FB+iaSWUfaISTWmumvYlyWGcx4qQ/rtLb3gC7jPho8VPUi6y57cw
        WNWveWIqrWRy9IY4Sz3paxCfdvhPmzYxsu20OK0GLth+TM+rPkk8rtJ0NGHOGyKUmCHFBV5wFKl3xRyXCbA1k/HsUnArm7oV
        9hET68fK0sNHMKE7PNM5hA7XC/1p2ElAz0K43iIQnCocNe1alsM4xUXCsOiDF7eLMhiaNt3P2PURWhRkewno6tRrc0kyZuTO
        8PSNMb1GimoNEemMXSG4uGmGmknbaaEV
        """

    static let records3Checked = """
        KLUv/WRhG3UbAMaVMRiQKelTFDz9Q1OwuyyalFKmlNIG1T8qcAEyACcAJgCfR1u0kc8tksYZlDp5KrxLboitimhG5LdbErEZ
        ForiUAgkChAJBwkDhIECYByKAIJCITMvU4eyj3GVOHJ6ZY2GTAl9LD1dct94FdGMyG+XnjdcpE2lTp4KA2Pp6bJGg7K7SpzJ
        XqYO5e64MaohmYtfs1xx1IpqSObi1+yIg1bEhoWiimhG5HdLrkhSJ0+Fn1u0kc8tSp08Fd4ltyqimd9uyW2waEroAYInqKLL
        t88acgwIEegaVckDEkAgEAQaTZaTCCGamZltGxIsUnkhpRRFYMLbKFkvcxf9v34qIXHEw34MJEygb14BCBYINH4jESyNRNmk
        8qAMjwFagIWzBIgQur/gfeLk1hzQ8kFl4QasdwAo+XE1UDKps69EYakdw9aID5fugAi0PIgWkI4iHBo2Vag0lRoOsABteuOp
        oaiwARTTFGOS8sJYHDYIwd4rns2dauzci7N69rMCfUyF57EqkFE4yB+kxEcyVw6Vtx5TMxh1s08hBaYe4dEdMpaaRBF6WNB0
        B5DofmUi8CgS+abMhSPUCPrnPSJp3XR9arLdZJ/bDzxIBQjjqAH3p5KJxcmew9BzoUB6jKxa4586oOLY4K6Sl0LEXiMqQg8I
        Pt+FKdMAvpTE/rjBiO4e8WpOqj1aTxbbVT7X/UQpPREd4X37UPnDBA/QDTCghsofhHW1hHRhniQvaFqFv0JjKZr2JUlCEdF/
        JVhiifVi3165/eK9eGnv1ETJY+VAXbVmFRrL5HgOdbRyEH8P2d9tQ6xD5NXsIeYaxvEanSrYwgMKmPORITmMUFxgBI6C+q7J
        eNcLoDUxx8qBXmkV/RkdQOcTBP2tw08UcqoLSSKuGIp/FB+iaSWUfaISTWmumvYlyWGcx4qQ/rtLb3gC7jPho8VPUi6y57cw
        WNWveWIqrWRy9IY4Sz3paxCfdvhPmzYxsu20OK0GLth+TM+rPkk8rtJ0NGHOGyKUmCHFBV5wFKl3xRyXCbA1k/HsUnArm7oV
        9hET68fK0sNHMKE7PNM5hA7XC/1p2ElAz0K43iIQnCocNe1alsM4xUXCsOiDF7eLMhiaNt3P2PURWhRkewno6tRrc0kyZuTO
        8PSNMb1GimoNEemMXSG4uGmGmknbaaEV76+oxQ==
        """

    static let records19Plain = """
        KLUv/WBhG20XANbYNhSgmxuTYnhb5qg6I5HdO6UE/WpVPDoALQAtAGNSJ0+FD9tapKnwPmuRomNSJ0+FD7dkkGZVRDMi99vt
        kQAPAQEDAQUMCNegwJCwYBAgEAMBBAcBDgFz8Ws2ihZ1JY7Yy9ShBN1cJY70dI1XMWQ3JfSx9HS0ZIhZFdGMyG/3SsatRQpu
        yQjXWEc2JfSx9HS0xqLrHOXmKnGCYi9ThxKvWUbZUQ2dzMWv2WDDaGVUQxI0qyKaEfnd55YMCmuRxqROngofY2uRpnK8rUUK
        GZM6eSp8uCVvVkU0cyL3O4IHqILKt88a4hwBEcCTGg4SSCAIJGrWwBhjjDGGiIg2aQw8EsOqtjEBuyPh+xPWMc6V84myGm1+
        1BwxUBcqUlPLU2lBfjsAEoTBPGIel0Zo8SaMb7GiNFwRutJ2Knpb5SqyOac0DLxQiwcyBPuuzAY02E9T2i3X3TFzDnXuD9bv
        BOIUAOWG35vF/srsdVKHVFVHiu9HSG8oLp+TpTSY+VxRGlPggQJ60mnxT6pfYqZP//IM+E4N2XSaWK9l5YApPo1EAF0Q4uYZ
        PDAYaLRdLL4JsUJ6qahGlPk0saTkl4Nj5wtqu5/n3m0at4iCimvBoOEss6A+bwIigWEIV8pYoNKEhEhGG0q0IqHbYtNQkR1t
        Fm0csaAMaJDvB2+/tQEoM5z1goRX9c0p4Y4o7o+gvpGkl4fCUkYynw+Xe9XsoqiehlXJsYlaRJAT9hyYx2mZNkBl1rdYWVBI
        gRxVKbYkjhEtFxA0xxe2jiTxB4xeVPtFE08TKiVNwqJkRoW4wclqL8HXZeDn12Q7CksFoizhUtGFOtyPkt6wuByNdNIC/UIc
        MImtMsdTgm5IloztKB2BMDBPxePaCE1OmZklaOWGq/5VdUEoqdQfgqBD5Q6ohIN0hsHsCa6gBYnWFc8HtXRqx/EIhGAWSZ6n
        yMMBXWjPWOW6XqgT8ATmRgRvZ1FnaiweISr3CJzA8SwHy1RbQKcV
        """

    static let records19Checked = """
        KLUv/WRhG20XANbYNhSgmxuTYnhb5qg6I5HdO6UE/WpVPDoALQAtAGNSJ0+FD9tapKnwPmuRomNSJ0+FD7dkkGZVRDMi99vt
        kQAPAQEDAQUMCNegwJCwYBAgEAMBBAcBDgFz8Ws2ihZ1JY7Yy9ShBN1cJY70dI1XMWQ3JfSx9HS0ZIhZFdGMyG/3SsatRQpu
        yQjXWEc2JfSx9HS0xqLrHOXmKnGCYi9ThxKvWUbZUQ2dzMWv2WDDaGVUQxI0qyKaEfnd55YMCmuRxqROngofY2uRpnK8rUUK
        GZM6eSp8uCVvVkU0cyL3O4IHqILKt88a4hwBEcCTGg4SSCAIJGrWwBhjjDGGiIg2aQw8EsOqtjEBuyPh+xPWMc6V84myGm1+
        1BwxUBcqUlPLU2lBfjsAEoTBPGIel0Zo8SaMb7GiNFwRutJ2Knpb5SqyOac0DLxQiwcyBPuuzAY02E9T2i3X3TFzDnXuD9bv
        BOIUAOWG35vF/srsdVKHVFVHiu9HSG8oLp+TpTSY+VxRGlPggQJ60mnxT6pfYqZP//IM+E4N2XSaWK9l5YApPo1EAF0Q4uYZ
        PDAYaLRdLL4JsUJ6qahGlPk0saTkl4Nj5wtqu5/n3m0at4iCimvBoOEss6A+bwIigWEIV8pYoNKEhEhGG0q0IqHbYtNQkR1t
        Fm0csaAMaJDvB2+/tQEoM5z1goRX9c0p4Y4o7o+gvpGkl4fCUkYynw+Xe9XsoqiehlXJsYlaRJAT9hyYx2mZNkBl1rdYWVBI
        gRxVKbYkjhEtFxA0xxe2jiTxB4xeVPtFE08TKiVNwqJkRoW4wclqL8HXZeDn12Q7CksFoizhUtGFOtyPkt6wuByNdNIC/UIc
        MImtMsdTgm5IloztKB2BMDBPxePaCE1OmZklaOWGq/5VdUEoqdQfgqBD5Q6ohIN0hsHsCa6gBYnWFc8HtXRqx/EIhGAWSZ6n
        yMMBXWjPWOW6XqgT8ATmRgRvZ1FnaiweISr3CJzA8SwHy1RbQKcV76+oxQ==
        """

    static let farChecked = """
        KLUv/aSCHAYAZAgAJBA+0nVMtlWrNieOgmE4EONwT5F1uEUcy3cCxiynOKBVqL+vv08rJUAOrTUbR1km2AtbiWjGwryDmtMU
        O3QpWCMY/Hejs1+JQKFPnPmL3NQH/tTXjR2onx0fexYWpZooOCq8Iv4Q3Y6SFYftdSLR6iTVifdaKS50txu/uu5AhcHAm1gv
        YCcHCBHv5VgcpJ97VwHe6fl7YK9nBnfwK+87GF0OvZ4M2Q+LjBsKD65M/t071cwvSMgZiTW/kK1oAF5lJAlt9vou/3LE6a5H
        Ifr7rd+K3NLZ6A78HYcL6XNj5iee934/11Gy2nAMnD2dMfjIxz0wXvLYw8oPAvugULAdHckmmVoBAAL7/jmYAgIAEFoCABBa
        ZQAAAAIAfsINEQV+2wMgRKCTCQ==
        """

    static let smallWindow = """
        KLUv/QQAxAUA0sQQF6AnbWY900/83ydUDaCV3d07ceM9PDUCeLbaX/0kxz21LPxZ/baxd1UzEe/Mqn5jFwmiQoAzMIfCIRgC
        ZJBCh4AQAVCowLh91iADkUCnAxEkCEGSlGZGRgtTkHSxwjS4CF3MxZiej3bYqDjTATtRx7pgjCxibEq098zkUxK7JrqjBme+
        BdBGdIM6V0uAIcxg2L459pLqslSEcnrwifAqj2MHJgdUngMJ7n90vIKolQNaZQGfAjwFANNFDYgiQcbcZ3K7qpmId2Z1s5nY
        Xp3EuKeWhT8bqdorFQKcgTmQ4UKFQzAEyMgXOgSEKBJkjDEmS6ih4df/MzADiXLaESAECQFUaiUyIkRhmgMLRg16uY7heR8s
        xsnyMCo4U5LtOXrtxjnyS6QdHeJCpslj37jFEcJfQNwQSKgDc4Sbc1Qcz/LhbNJnfvzlBrI8PrhynNXwdmi8qR+CpJgmVOga
        DRCr5AQAk8UMgDMwBzKcvjWtPPpI2pY+8W4uf60Ec1EvDetuLkSRIGMMFQKcgTmQQQoVDsEQIONX6BBQSaiB7Wvsd0BjtDER
        KAQIUoJCwUwgI0nbBpDgzFhuM53WV9muHQPvsJ32C3X3bqxEW/hkg9RrG2X2Imb0tQV1y80R9YlKUroaaf1dHBc5RJAkBOsi
        6aZAtfPCVwpq44B3Fwh1pVQBBAUA40UNh4AQRYKMb2LdVMxDO9uX75P1WjcV89Cu7OUT9RI1VAhwBuZAxl2ocAiGABmZhQ4B
        IYoEUaFNqKHt7v8ZUDMrHRGcEC04NUKaFLQYiZRdJySLRoUh5SqlIlHecnmdsi8Pn/7kV0xDFBRnQOthl4FVW0qR+Blflzt0
        mG3PieGezWZhgLm/Wgt9tfad7OcoZP0M/w1r78rO0AYCSRKPKrwEANMFDcYYY3JRLw3rbi7yrzV99Nm29GkkvjWtPPqIERc6
        BIQoEmQMFQKcgTmQcRcqHIIhQEYRFwpHqGHp7c9uUDNsOBEoBEmlSJJAZGamSQf02g8T7YgnrZPBpjqrE0NN5pTmFTeY4suV
        +JoMIlwwBqNrzDaLDFzGVXG1qMTY7HyTRe5FjLrDzqY3cXOdpzY1nRbeLFMFcBW0BAAjhQvqJId7aln4s/ptE9tVzUS8M6v6
        bULqa6gQ4AzMgQy7UOEQDAEy9C50CAhRJMgER6hx7e7/GTADic4OEYwQIKGTDkkwEySJOiNTQc06eWSVNpRRCEooDO1Ti9Sx
        bN/RxavfiXWwM+rSDquqjANS4sEYmdIqfa125yM173wJVcjBwzfhc5N31fPw4jRdT5d+1fMAngkUBQCDRQxkaCbinVnVb5Pc
        ayLuqWXhz0aw9urEn23ERYUAZ2AOZGyhwiEYAmT8XOgQEKJIkDEmTqih5e7/GTADiZI6ESAIgZM57yhIkqRaDEhmsVjZ1DUG
        +GKWXAldy4FArhw9iY6y5FOk7IPnwDYvcHCIxzJWBigHGkl8zoEuqW+bt5dpQFxIPZtKNist82X0e0Nr6EfFYAAtoxS2SS0p
        I13rpQLVAAA4djg5OSJ9CgcAEgQFoJ1SXAB0oOCkjhmADe+vqMU=
        """
}
