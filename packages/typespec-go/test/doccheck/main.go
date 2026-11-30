// Command doccheck verifies doc comments of generated Go code with go/ast, which is what go doc,
// gopls and pkg.go.dev see (gofmt accepts a blank line between a comment and a declaration, which
// detaches the comment). For every non-test Go file below the given directories it reports:
//
//   - a comment group ending at most two lines above a declaration that is not attached to it;
//
//   - an exported top-level declaration without a doc comment (in grouped const, var and type
//     declarations, each exported spec needs its own comment or the group's);
//
//   - a method of an exported type without a doc comment.
//
//     go run . <dir>...
package main

import (
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
)

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "usage: doccheck <dir>...")
		os.Exit(2)
	}
	problems, files := 0, 0
	for _, root := range os.Args[1:] {
		err := filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
			if err != nil {
				return err
			}
			if d.IsDir() && d.Name() == "tsgo" {
				return filepath.SkipDir // the runtime, not generated code
			}
			if d.IsDir() || !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") {
				return nil
			}
			files++
			n, err := check(path)
			problems += n
			return err
		})
		if err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(2)
		}
	}
	if files == 0 {
		fmt.Fprintln(os.Stderr, "doccheck: no Go files")
		os.Exit(2)
	}
	if problems > 0 {
		fmt.Printf("%d problems in %d files\n", problems, files)
		os.Exit(1)
	}
}

func check(path string) (int, error) {
	fset := token.NewFileSet()
	file, err := parser.ParseFile(fset, path, nil, parser.ParseComments)
	if err != nil {
		return 0, err
	}
	problems := 0
	report := func(pos token.Pos, format string, args ...any) {
		fmt.Printf("%s: %s\n", fset.Position(pos), fmt.Sprintf(format, args...))
		problems++
	}
	attached := map[*ast.CommentGroup]bool{}
	for _, decl := range file.Decls {
		switch d := decl.(type) {
		case *ast.GenDecl:
			if d.Doc != nil {
				attached[d.Doc] = true
			}
			for _, s := range d.Specs {
				var doc *ast.CommentGroup
				var names []*ast.Ident
				switch s := s.(type) {
				case *ast.TypeSpec:
					doc, names = s.Doc, []*ast.Ident{s.Name}
				case *ast.ValueSpec:
					doc, names = s.Doc, s.Names
				default:
					continue
				}
				if doc != nil {
					attached[doc] = true
				}
				for _, n := range names {
					if n.IsExported() && doc == nil && d.Doc == nil {
						report(n.Pos(), "%s %s has no doc comment", d.Tok, n.Name)
					}
				}
			}
		case *ast.FuncDecl:
			if d.Doc != nil {
				attached[d.Doc] = true
				continue
			}
			if d.Recv == nil {
				if d.Name.IsExported() {
					report(d.Pos(), "func %s has no doc comment", d.Name.Name)
				}
			} else if d.Name.IsExported() && exportedReceiver(d.Recv) {
				report(d.Pos(), "method %s has no doc comment", d.Name.Name)
			}
		}
	}
	// A comment directly above a declaration that go/ast did not attach to it.
	for _, decl := range file.Decls {
		line := fset.Position(decl.Pos()).Line
		for _, c := range file.Comments {
			end := fset.Position(c.End()).Line
			if !attached[c] && end < line && end >= line-2 && c.End() > file.Name.End() {
				report(c.Pos(), "comment is detached from the declaration on line %d (a blank line separates them)", line)
			}
		}
	}
	return problems, nil
}

func exportedReceiver(recv *ast.FieldList) bool {
	if len(recv.List) == 0 {
		return false
	}
	t := recv.List[0].Type
	if s, ok := t.(*ast.StarExpr); ok {
		t = s.X
	}
	if ix, ok := t.(*ast.IndexExpr); ok {
		t = ix.X
	}
	id, ok := t.(*ast.Ident)
	return ok && id.IsExported()
}
