import sys;

def main(argv: list[str]) -> int {
    print("clearhorizon " + " ".join(argv));
    return 0;
}

with entry:__main__ {
    sys.`exit(main(sys.argv[1:]));
}
