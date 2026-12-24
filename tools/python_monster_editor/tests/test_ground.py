from rtcmonster.ground import sections


def test_beetle_requires_depth_even_inside_attack_range(beetle):
    data = beetle.data
    pattern = data["attack_patterns"][0]
    chase, start, hit = sections(data, pattern, 0)
    assert chase.contains(0, 35) and not start.contains(0, 35)
    assert start.contains(0, -34) and hit.contains(0, 34) and not hit.contains(0, -35)
    assert not start.contains(58, 0) and hit.contains(58, 0) and not hit.contains(58.1, 0)
    assert not sections(data, pattern, 47)[1].contains(0, 0)
    assert not sections(data, pattern, 240)[0].contains(0, 1)
    condition = next(s for s in data["behavior"]["states"] if s["id"] == "chase")["transitions"][1]["condition"]
    assert condition["all"][1] == {"type": "TargetDepthDistance", "op": "<=", "value": 34}


def test_frog_windup_and_contact_use_different_distances(frog):
    data = frog.data
    pattern = data["attack_patterns"][0]
    _, start, hit = sections(data, pattern, 40)
    assert start.contains(0, 50) and not hit.contains(0, 50)
    assert hit.contains(44, 0) and not hit.contains(40, 20)
    assert not hit.contains(0, 35) and hit.contains(0, 34)
    _, start, hit = sections(data, pattern, -41)
    assert not start.contains(0, 0) and not hit.contains(0, 0)
