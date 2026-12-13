# Build the TOML-flavoured configuration parser (JFlex + CUP + Java).
# Run `make` to build, `make demo` to run the demo, `make clean` to remove build output.

JAVAC    ?= javac
JAVA     ?= java

CUP      := libs/java-cup-11b.jar
CUP_RT   := libs/java-cup-11b-runtime.jar
JFLEX    := libs/jflex-full-1.9.1.jar

BUILD    := build
CP_BUILD := $(CUP):$(JFLEX)
CP_RUN   := $(CUP_RT):$(JFLEX):$(BUILD)

.PHONY: all demo clean

all: $(BUILD)/Main.class

# Lexer: JFlex with a custom skeleton that supports nested input streams (used by `import`)
$(BUILD)/Lexer.java: templates/lexer.jflex src/skeleton.nested
	mkdir -p $(BUILD)
	$(JAVA) -jar $(JFLEX) --nobak -d $(BUILD) --skel src/skeleton.nested templates/lexer.jflex

# Parser: CUP generates Parser.java and ParserSym.java
$(BUILD)/Parser.java: templates/parser.cup
	mkdir -p $(BUILD)
	$(JAVA) -jar $(CUP) -interface -destdir $(BUILD) templates/parser.cup

$(BUILD)/Main.class: $(BUILD)/Lexer.java $(BUILD)/Parser.java $(wildcard src/*.java)
	$(JAVAC) -cp $(CP_BUILD) -d $(BUILD) $(BUILD)/Lexer.java $(BUILD)/Parser.java $(BUILD)/ParserSym.java src/*.java

demo: all
	$(JAVA) -cp $(CP_RUN) Main tests/demo1.txt tests/demo2.txt tests/demo3.txt tests/demo4.txt

clean:
	rm -rf $(BUILD)