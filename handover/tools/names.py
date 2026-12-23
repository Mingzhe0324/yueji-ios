# Every bare lower-case name a type uses that nothing visible to it declares. Compare against a tree known to compile.
import re,glob,sys,os
import tree_sitter_swift, tree_sitter
P=tree_sitter.Parser(tree_sitter.Language(tree_sitter_swift.language()))
KIND="class_declaration"
def scan(root):
    allt=[];glob_names=set()
    for f in glob.glob(root+'/YueJi/*.swift'):
        src=open(f,'rb').read(); tree=P.parse(src).root_node
        def walk(n,outer):
            for c in n.children:
                if c.type==KIND or c.type=='protocol_declaration':
                    nm=c.child_by_field_name('name'); name=nm.text.decode().split('.')[-1] if nm else '?'
                    allt.append((os.path.basename(f),name,c,src,outer)); walk(c,outer+[name])
                else: walk(c,outer)
        walk(tree,[])
        def tops(n):
            for c in n.children:
                if c.type in('function_declaration','property_declaration'):
                    glob_names.update(re.findall(r'\b(?:func|var|let)\s+(\w+)',c.text.decode()[:400]))
                elif c.type not in(KIND,'protocol_declaration') : tops(c) if c.type in('ERROR','statements') else None
        tops(tree)
    uses={};decl={}
    for f,name,c,src,outer in allt:
        d=decl.setdefault(name,set()); u=set()
        def rec(n,parent):
            if n is not c and n.type in(KIND,'protocol_declaration'): return
            if n.type=='simple_identifier':
                t=n.text.decode(); pt=parent.type
                prev=src[max(0,n.start_byte-1):n.start_byte]
                nxt=src[n.end_byte:n.end_byte+1]
                if pt in('pattern','function_declaration','parameter','lambda_parameter','enum_entry','lambda_literal','lambda_function_type_parameters','capture_list_item','protocol_function_declaration','for_statement','if_statement','guard_statement','catch_block','associatedtype_declaration','type_parameter','value_binding_pattern','while_statement') : d.add(t)
                if prev!=b'.' and nxt!=b':' and prev not in(b'$',b'\\'): 
                    if pt not in('pattern','function_declaration','parameter','lambda_parameter','enum_entry','value_argument_label','navigation_suffix','simple_user_type'): u.add(t)
            for k in n.children: rec(k,n)
        rec(c,c)
        d.update(re.findall(r'\b(?:var|let|func|case)\s+(\w+)',c.text.decode()))
        uses.setdefault((f,name),[set(),outer]); uses[(f,name)][0]|=u
    res={}
    for (f,name),(u,outer) in uses.items():
        vis=set(decl[name])|glob_names
        for o in outer: vis|=decl.get(o,set())
        for x in u-vis: res[(name,x)]=f
    return res
a=scan(sys.argv[1]); b=scan(sys.argv[2])
new=sorted((f,k) for k,f in b.items() if k not in a)
known={x for _,x in a}
print('baseline unresolved',len(a),'new',len(new))
for f,(t,x) in new: print(f,t,x,'' if x in known else '  <- never seen before')
